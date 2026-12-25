# frozen_string_literal: true

module Mailvoidr
  # Talks to the Mailvoidr API. Safe to share between threads.
  class Client
    DEFAULT_BASE_URL = "https://api.mailvoidr.com/api/v1"

    METHODS = { get: Net::HTTP::Get, post: Net::HTTP::Post, delete: Net::HTTP::Delete }.freeze
    NETWORK_ERRORS = [
      SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError,
      Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Net::ProtocolError
    ].freeze
    private_constant :METHODS, :NETWORK_ERRORS

    attr_reader :emails, :audiences, :campaigns, :sandbox

    # [api_key]     defaults to the MAILVOIDR_API_KEY environment variable
    # [timeout]     seconds to wait for a connection, and for each read or write
    # [max_retries] retries after a network error, 429 or 5xx. Only reads and sends
    #               with an idempotency key are retried, so an email is never sent twice
    def initialize(api_key = nil, base_url: DEFAULT_BASE_URL, timeout: 30, max_retries: 2)
      @api_key = [api_key, ENV["MAILVOIDR_API_KEY"]].find { |key| !key.to_s.empty? }
      unless @api_key
        raise Error, 'Missing API key. Pass Mailvoidr::Client.new("mailvoidr_...") or set MAILVOIDR_API_KEY.'
      end

      @base_url = base_url.sub(%r{/+\z}, "")
      @timeout = timeout
      @max_retries = max_retries

      @emails = Emails.new(self)
      @audiences = Audiences.new(self)
      @campaigns = Campaigns.new(self)
      @sandbox = Sandbox.new(self)
    end

    # Keeps the API key out of logs and error pages.
    def inspect
      "#<#{self.class.name} #{@base_url}>"
    end

    # @private
    def request(method, path, body: nil, query: {}, idempotency_key: nil)
      uri = URI(@base_url + path)
      query = query.reject { |_, value| value.nil? || value == "" }
      uri.query = URI.encode_www_form(query) unless query.empty?
      payload = JSON.generate(body) if body
      retries = method == :get || idempotency_key ? @max_retries : 0
      attempt = 0

      loop do
        attempt += 1
        begin
          response = perform(build(method, uri, payload, idempotency_key), uri)
        rescue Timeout::Error
          raise Error, "Request timed out after #{@timeout}s." if attempt > retries
        rescue *NETWORK_ERRORS => e
          raise Error, "Could not reach Mailvoidr: #{e.message}" if attempt > retries
        else
          status = response.code.to_i
          return parse(response, status) unless attempt <= retries && (status == 429 || status >= 500)
        end

        sleep(delay(attempt, response))
        response = nil
      end
    end

    private

    def build(method, uri, payload, idempotency_key)
      request = METHODS.fetch(method).new(uri)
      request["Authorization"] = "Bearer #{@api_key}"
      request["Accept"] = "application/json"
      request["User-Agent"] = "mailvoidr-ruby/#{VERSION}"
      request["Idempotency-Key"] = idempotency_key if idempotency_key
      if payload
        request["Content-Type"] = "application/json"
        request.body = payload
      elsif method == :post
        request.body = ""
        request["Content-Type"] = "application/json"
      end
      request
    end

    def perform(request, uri)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = http.read_timeout = http.write_timeout = @timeout
      http.max_retries = 0 # Net::HTTP would otherwise retry on its own.
      http.start { |connection| connection.request(request) }
    end

    def delay(attempt, response)
      retry_after = response && response["Retry-After"]
      return [retry_after.to_i, 30].min if retry_after&.match?(/\A\d+\z/)

      [0.5 * (2**(attempt - 1)), 8].min + (rand * 0.25)
    end

    def parse(response, status)
      text = response.body.to_s.dup.force_encoding(Encoding::UTF_8)
      body =
        begin
          JSON.parse(text, symbolize_names: true)
        rescue JSON::ParserError
          text
        end

      if status.between?(200, 299)
        return body if body.is_a?(Hash)

        raise Error.new("Could not read the response from Mailvoidr.", status: status, body: body)
      end

      data = body.is_a?(Hash) ? body : {}
      errors = data[:errors].is_a?(Hash) ? data[:errors] : {}
      raise Error.new(error_message(status, data, errors), status: status, errors: errors, body: body)
    end

    def error_message(status, data, errors)
      if status.between?(300, 399)
        return "Unexpected redirect (HTTP #{status}). Check that base_url points at the Mailvoidr API."
      end

      [data[:error], data[:message], *errors.values.flatten]
        .find { |message| message.is_a?(String) && !message.empty? } ||
        "Mailvoidr returned HTTP #{status}."
    end
  end
end
