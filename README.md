# Mailvoidr for Ruby

The official Mailvoidr SDK for Ruby. It needs Ruby 3.0+ and has no dependencies.

```bash
bundle add mailvoidr
```

## Send an email

```ruby
require "mailvoidr"

mailvoidr = Mailvoidr::Client.new("mailvoidr_live_...") # or set MAILVOIDR_API_KEY and leave it out

email = mailvoidr.emails.send(
  from: "Acme <hello@yourdomain.com>",
  to: "jane@example.com",
  subject: "Welcome to Acme",
  html: "<p>Thanks for signing up!</p>"
)

puts email[:id], email[:status] # "queued"
```

The `from` domain must be verified in your workspace. `to`, `cc` and `bcc` take one address or a list, up to 50 in total. To send a saved template, pass `template_id` and `variables` instead of `html` and `text`.

Results are hashes with symbol keys.

### Check delivery

```ruby
status = mailvoidr.emails.get(email[:id])
puts status[:status], status[:recipients]
```

### Avoid double sends

With an idempotency key, a retry returns the first result and doesn't send again:

```ruby
mailvoidr.emails.send(from: "...", to: "...", subject: "...", text: "...", idempotency_key: "welcome-#{user.id}")
```

## Test in the sandbox

Use a test key (`mailvoidr_test_...`). Every email is caught in your sandbox and never reaches a real inbox:

```ruby
page = mailvoidr.sandbox.messages.list(search: "Welcome")
message = mailvoidr.sandbox.messages.get(page[:data][0][:id]) # message[:html_body], message[:analysis]
source = mailvoidr.sandbox.messages.raw(page[:data][0][:id])
```

`mark_all_read` marks every message as read and `clear` deletes them all.

## Audiences and campaigns

These need a live key with the right scopes.

```ruby
audience = mailvoidr.audiences.create(name: "Newsletter")

mailvoidr.audiences.add_subscriber(audience[:id], email: "jane@example.com", first_name: "Jane", tags: ["beta"])

# Saved as a draft. You send it from the Mailvoidr dashboard.
mailvoidr.campaigns.create(
  name: "March update",
  audience_id: audience[:id],
  from: "news@yourdomain.com",
  subject: "What we shipped in March",
  html: "<p>...</p>"
)
```

## Errors

```ruby
begin
  mailvoidr.emails.send(from: "...", to: "...", subject: "...", text: "...")
rescue Mailvoidr::Error => e
  e.status  # 401, 402 (plan limit), 403, 422, 429 ... 0 if there was no response
  e.message # a plain explanation from the API
  e.errors  # { from: ["The from field must be a valid email address."] }
end
```

## Options

```ruby
Mailvoidr::Client.new("mailvoidr_live_...",
  timeout: 10,      # seconds, default 30
  max_retries: 3,   # for network errors, 429 and 5xx, default 2
  base_url: "https://api.mailvoidr.com/api/v1")
```

Only reads and sends with an idempotency key are retried, so an email is never sent twice by accident.
