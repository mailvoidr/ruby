# frozen_string_literal: true

module Mailvoidr
  # Raised when Mailvoidr rejects a request or cannot be reached.
  class Error < StandardError
    # HTTP status, or 0 when there was no response.
    attr_reader :status

    # Validation messages per field, e.g. <tt>{ from: ["The from field ..."] }</tt>.
    attr_reader :errors

    # The parsed response body.
    attr_reader :body

    def initialize(message, status: 0, errors: {}, body: nil)
      super(message)
      @status = status
      @errors = errors
      @body = body
    end
  end
end
