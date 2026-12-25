# frozen_string_literal: true

module Mailvoidr
  # Shared by every group of API calls.
  class Resource
    def initialize(client)
      @client = client
    end

    private

    def escape(id)
      URI.encode_www_form_component(id.to_s).gsub("+", "%20")
    end
  end

  class Emails < Resource
    # Sends an email. With a test key it is caught in your sandbox and never
    # delivered; with a live key it goes to real inboxes.
    #
    # Fields: from, from_name, to, cc, bcc, reply_to, subject, html, text,
    # template_id, template_version_id, variables, track_opens, track_clicks.
    #
    # With an +idempotency_key+, a retry returns the first result for 24 hours
    # and doesn't send again.
    def send(idempotency_key: nil, **email)
      @client.request(:post, "/mail/send", body: email, idempotency_key: idempotency_key)
    end

    # Delivery status of a live send. Needs a live key.
    def get(id)
      @client.request(:get, "/mail/sends/#{escape(id)}")
    end
  end

  # Needs a live key with the audiences scope.
  class Audiences < Resource
    # Fields: name, description, double_opt_in (on by default), from_name, from_email.
    def create(**audience)
      @client.request(:post, "/mail/audiences", body: audience)[:audience]
    end

    # Adds someone to an audience. With double opt-in they get a confirmation
    # email and stay "pending" until they confirm.
    #
    # Fields: email, first_name, last_name, fields, tags, consent_attested, consent_text.
    def add_subscriber(audience_id, **subscriber)
      @client.request(:post, "/mail/audiences/#{escape(audience_id)}/subscribers", body: subscriber)[:subscriber]
    end
  end

  # Needs a live key with the campaigns scope.
  class Campaigns < Resource
    # Saves a draft campaign. You send it from the Mailvoidr dashboard.
    #
    # Fields: name, audience_id, from, from_name, reply_to, subject, preview_text,
    # html, text, template_id, variables, timezone, targets_us, ab_enabled,
    # ab_subject_a, ab_subject_b, ab_test_share, ab_wait_minutes.
    def create(**campaign)
      @client.request(:post, "/mail/campaigns", body: campaign)[:campaign]
    end
  end

  # Needs a test key (mailvoidr_test_...).
  class Sandbox < Resource
    attr_reader :messages

    def initialize(client)
      super
      @messages = SandboxMessages.new(client)
    end

    # Your sandbox inbox and its SMTP credentials.
    def get
      @client.request(:get, "/sandbox")
    end

    # Puts a test email in the sandbox. It is caught, never delivered.
    def send(**email)
      @client.request(:post, "/sandbox/send", body: email)
    end
  end

  class SandboxMessages < Resource
    # One page of caught messages, newest first. For the next page pass
    # +cursor: page[:meta][:next_cursor]+.
    def list(search: nil, unread: nil, read: nil, cursor: nil)
      @client.request(:get, "/sandbox/messages", query: { search: search, unread: unread, read: read, cursor: cursor })
    end

    # One message with its content and spam check. Marks it as read.
    def get(id)
      @client.request(:get, "/sandbox/messages/#{escape(id)}")[:message]
    end

    # The full MIME source of a message.
    def raw(id)
      @client.request(:get, "/sandbox/messages/#{escape(id)}/raw")[:raw]
    end

    # Marks every message as read. Returns how many changed.
    def mark_all_read
      @client.request(:post, "/sandbox/messages/mark-all-read")[:count]
    end

    # Deletes every message in the sandbox. Returns how many were deleted.
    def clear
      @client.request(:delete, "/sandbox/messages")[:count]
    end
  end
end
