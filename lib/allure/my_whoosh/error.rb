# frozen_string_literal: true

module Allure
  module MyWhoosh
    # Failures of reading a MyWhoosh account (docs/dev/REMOTE-IMPORTS.md).
    # Messages never carry the password, the access token or the refresh
    # token.
    class Error < StandardError
      # The sign-in endpoint refused the e-mail address or the password, or
      # asked for a device the account has not trusted yet. `payload` is the
      # answer's body (never the request's), kept for the probe; it carries no
      # password.
      class InvalidCredentials < Error
        attr_reader :payload

        def initialize(message = nil, payload: nil)
          @payload = payload
          super(message)
        end
      end

      # The account is right, but MyWhoosh wants this device approved first
      # (release 6.3): it mailed a link, and the same `DeviceId` must come back
      # once the member has approved it (docs/dev/REMOTE-IMPORTS.md).
      class DeviceApproval < Error
        attr_reader :payload

        def initialize(message = nil, payload: nil)
          @payload = payload
          super(message)
        end
      end

      # An authenticated call answered 401: the access token has died and the
      # owner must sign in again.
      class SessionExpired < Error; end

      # HTTP 429. `retry_after` is the server's hint in seconds, when it sent
      # one.
      class RateLimited < Error
        attr_reader :retry_after

        def initialize(retry_after = nil, message = nil)
          @retry_after = retry_after
          super(message)
        end
      end

      # HTTP 404, or an activity that carries no activity file.
      class NotFound < Error; end

      # Transport failure, timeout, 5xx or an unexpected answer.
      class Unavailable < Error; end
    end
  end
end
