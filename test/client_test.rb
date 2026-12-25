# frozen_string_literal: true

require "minitest/autorun"
require "socket"
require "mailvoidr"

class ClientTest < Minitest::Test
  MSG = { from: "Acme <a@b.com>", to: "c@d.com", subject: "s", text: "t" }.freeze

  def teardown
    @server&.close
    @thread&.kill
  end

  # A real local HTTP server that gives one canned reply per request.
  # A reply is [status, body, headers]; :drop closes the connection, :hang never answers.
  def client(*replies, **options)
    @calls = []
    @server = TCPServer.new("127.0.0.1", 0)
    @thread = Thread.new do
      Thread.current.report_on_exception = false # closing the server ends accept
      loop do
        socket = @server.accept
        @calls << read_request(socket)
        reply = replies.shift
        next socket.close if reply == :drop
        next if reply == :hang

        status, body, headers = reply
        body = JSON.generate(body) unless body.is_a?(String)
        socket.write "HTTP/1.1 #{status} X\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n"
        (headers || {}).each { |k, v| socket.write "#{k}: #{v}\r\n" }
        socket.write "\r\n#{body}"
        socket.close
      end
    end
    c = Mailvoidr::Client.new("mailvoidr_live_abc", base_url: "http://127.0.0.1:#{@server.addr[1]}/api/v1/", **options)
    c.define_singleton_method(:sleep) { |seconds| (@slept ||= []) << seconds }
    c
  end

  def read_request(socket)
    verb, uri = socket.gets.split
    headers = {}
    while (line = socket.gets.chomp) != ""
      key, value = line.split(": ", 2)
      headers[key.downcase] = value
    end
    raw = socket.read(headers["content-length"].to_i)
    { verb: verb, uri: uri, headers: headers, body: raw.empty? ? nil : JSON.parse(raw) }
  end

  def test_sends_an_email
    c = client([202, { success: true, id: "e1", status: "queued" }])
    result = c.emails.send(**MSG, idempotency_key: "order-1")
    assert_equal "e1", result[:id]
    call = @calls.first
    assert_equal ["POST", "/api/v1/mail/send"], call.values_at(:verb, :uri)
    assert_equal "Bearer mailvoidr_live_abc", call[:headers]["authorization"]
    assert_equal "application/json", call[:headers]["accept"]
    assert_equal "application/json", call[:headers]["content-type"]
    assert_equal "order-1", call[:headers]["idempotency-key"]
    assert_equal "mailvoidr-ruby/#{Mailvoidr::VERSION}", call[:headers]["user-agent"]
    assert_equal MSG.transform_keys(&:to_s), call[:body]
  end

  def test_error_messages
    [
      [402, { error: "Plan limit." }, "Plan limit."],
      [422, { message: "Bad from.", errors: { from: ["Bad from."] } }, "Bad from."],
      [422, { errors: { from: ["Bad from."] } }, "Bad from."],
      [422, { error: "Nope", errors: [] }, "Nope"],
      [500, "<html>", "Mailvoidr returned HTTP 500."],
      [302, "", "Unexpected redirect (HTTP 302). Check that base_url points at the Mailvoidr API."],
      [200, "<html>", "Could not read the response from Mailvoidr."]
    ].each do |status, body, message|
      c = client([status, body, { "Location" => "/x" }])
      error = assert_raises(Mailvoidr::Error) { c.emails.send(**MSG) }
      assert_equal [status, message], [error.status, error.message]
      assert_equal 1, @calls.size, "a send without a key must never be retried"
      teardown
    end
  end

  def test_field_errors
    c = client([422, { message: "Bad.", errors: { from: ["Bad."] } }])
    assert_equal({ from: ["Bad."] }, assert_raises(Mailvoidr::Error) { c.emails.send(**MSG) }.errors)
  end

  def test_retries_a_send_with_a_key
    c = client([429, {}, { "Retry-After" => "7" }], [503, {}], :drop, [202, { id: "x" }], max_retries: 3)
    assert_equal "x", c.emails.send(**MSG, idempotency_key: "k")[:id]
    assert_equal 4, @calls.size
    slept = c.instance_variable_get(:@slept)
    assert_equal 7, slept[0]
    assert_in_delta 1.125, slept[1], 0.126
    assert_in_delta 2.125, slept[2], 0.126
  end

  def test_gives_up_after_the_last_retry
    c = client([500, {}], [500, {}], [500, {}])
    assert_equal 500, assert_raises(Mailvoidr::Error) { c.emails.get("e1") }.status
  end

  def test_a_dropped_send_without_a_key_is_not_retried
    c = client(:drop)
    error = assert_raises(Mailvoidr::Error) { c.emails.send(**MSG) }
    assert_match(/Could not reach/, error.message)
    assert_equal [0, 1], [error.status, @calls.size]
  end

  def test_timeout
    c = client(:hang, timeout: 0.05)
    assert_match(/timed out/, assert_raises(Mailvoidr::Error) { c.emails.send(**MSG) }.message)
  end

  def test_get_escapes_the_id
    c = client([200, { id: "e", status: "sent" }])
    assert_equal "sent", c.emails.get("e/1 2")[:status]
    assert_equal "/api/v1/mail/sends/e%2F1%202", @calls[0][:uri]
  end

  def test_newsletter
    c = client([201, { audience: { id: "a1" } }], [201, { subscriber: { status: "pending" } }], [201, { campaign: { id: "c1" } }])
    assert_equal "a1", c.audiences.create(name: "News", double_opt_in: false)[:id]
    assert_equal "pending", c.audiences.add_subscriber("a1", email: "j@x.com")[:status]
    assert_equal "c1", c.campaigns.create(name: "Launch")[:id]
    assert_equal({ "name" => "News", "double_opt_in" => false }, @calls[0][:body])
    assert_equal "/api/v1/mail/audiences/a1/subscribers", @calls[1][:uri]
  end

  def test_sandbox
    c = client(
      [200, { inbox: nil, stats: nil }], [202, { status: "captured" }],
      [200, { data: [{ id: "m1" }], meta: { next_cursor: nil } }],
      [200, { message: { html_body: "<p>é</p>" } }], [200, { raw: "From: a@b.com\r\n\r\nhello" }],
      [200, { success: true, count: 2 }], [200, { success: true, count: 3 }]
    )
    assert_nil c.sandbox.get[:inbox]
    assert_equal "captured", c.sandbox.send(**MSG)[:status]
    assert_equal "m1", c.sandbox.messages.list(search: "hi you", unread: true)[:data][0][:id]
    assert_equal "/api/v1/sandbox/messages?search=hi+you&unread=true", @calls[2][:uri]
    assert_equal "<p>é</p>", c.sandbox.messages.get("m1")[:html_body]
    assert_equal "From: a@b.com\r\n\r\nhello", c.sandbox.messages.raw("m1")
    assert_equal 2, c.sandbox.messages.mark_all_read
    assert_equal 3, c.sandbox.messages.clear
    assert_equal ["DELETE", "/api/v1/sandbox/messages"], @calls[6].values_at(:verb, :uri)
  end

  def test_api_key
    saved = ENV.delete("MAILVOIDR_API_KEY")
    assert_match(/Missing API key/, assert_raises(Mailvoidr::Error) { Mailvoidr::Client.new }.message)
    ENV["MAILVOIDR_API_KEY"] = "from_env"
    refute_includes Mailvoidr::Client.new.inspect, "from_env"
  ensure
    ENV["MAILVOIDR_API_KEY"] = saved
  end
end
