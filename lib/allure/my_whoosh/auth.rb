# frozen_string_literal: true

require "base64"
require "json"
require "securerandom"
require "time"

module Allure
  module MyWhoosh
    # Signs in to MyWhoosh's web API (docs/dev/REMOTE-IMPORTS.md). MyWhoosh
    # publishes no API and no token lifetime: the sign-in answer carries an
    # access token, a refresh token and the player id, and the probe task
    # reports what else it holds. The application keeps the tokens, never the
    # password.
    class Auth
      LOGIN_PATH = "/http-service/api/login"
      # What the web and mobile clients announce. The API answers a bare agent
      # with a JSON object all the same, but the game's own pair is what the
      # probe measured.
      PLATFORM = "Android"
      LOGIN_ACTION = 1001

      Tokens = Data.define(:access_token, :refresh_token, :whoosh_id, :device_id, :expires_at, :raw) do
        def initialize(access_token:, refresh_token: nil, whoosh_id: nil, device_id: nil, expires_at: nil, raw: nil)
          super
        end
      end

      def initialize(http: Http.new, clock: -> { Time.now })
        @http = http
        @clock = clock
      end

      # MyWhoosh declares no lifetime in the answer, but its access token is a
      # JWT: the `exp` claim is the only end the connection can show. Public so
      # the probe can read a token it stored on an earlier run.
      def self.jwt_expires_at(token)
        payload = token.to_s.split(".")[1]
        return nil if payload.nil? || payload.empty?

        padded = payload + ("=" * ((4 - (payload.length % 4)) % 4))
        claims = JSON.parse(Base64.urlsafe_decode64(padded))
        expiry = claims["exp"] || claims["Exp"]
        expiry && Time.at(expiry.to_i)
      rescue ArgumentError, JSON::ParserError
        nil
      end

      def sign_in(email:, password:, device_id: nil)
        # The device id is the key MyWhoosh verifies: the account approves a
        # device once by e-mail (release 6.3), and the same id must come back
        # for the approval to apply, so a caller that keeps it across attempts
        # can supply it.
        device = device_id.to_s
        response = @http.post_login(LOGIN_PATH, {
          "Username" => email.to_s,
          "Password" => password.to_s,
          "Platform" => PLATFORM,
          "Action" => LOGIN_ACTION,
          "CorrelationId" => SecureRandom.uuid,
          "DeviceId" => device.empty? ? SecureRandom.uuid : device,
          "Authorization" => ""
        })
        if response.status == 429
          raise Error::RateLimited.new(response.retry_after, "sign-in: HTTP 429")
        end
        if [ 400, 401, 403 ].include?(response.status)
          raise Error::InvalidCredentials, "sign-in: HTTP #{response.status}"
        end
        raise Error::Unavailable, "sign-in: HTTP #{response.status}" unless response.success?

        body = response.json
        raise Error::Unavailable, "sign-in: the answer is not JSON" if body.nil?

        success = body.key?("Success") ? body["Success"] : body["success"]
        if success == false
          message = "sign-in: #{text(body['Message'] || body['message']) || 'refused'}"
          raise device_approval?(body) ? Error::DeviceApproval.new(message, payload: body) : Error::InvalidCredentials.new(message, payload: body)
        end

        access_token = text(body["AccessToken"] || body["accessToken"])
        raise Error::Unavailable, "sign-in: no access token" if access_token.nil?

        expires_in = body["ExpiresIn"] || body["expiresIn"]
        Tokens.new(
          access_token:,
          refresh_token: text(body["RefreshToken"] || body["refreshToken"]),
          whoosh_id: text(body["WhooshId"] || body["whooshId"]),
          device_id: text(body["DeviceId"] || body["deviceId"]) || (device.empty? ? nil : device),
          expires_at: expires_in ? @clock.call + expires_in.to_f : self.class.jwt_expires_at(access_token),
          raw: body
        )
      end

      private

      # LoginType 6 is the device-approval challenge the probe measured; the
      # message is the fallback when the code moves.
      def device_approval?(body)
        body["LoginType"].to_s == "6" || body["Message"].to_s.match?(/device trust|verification required/i)
      end

      # A non-empty string, or nil: the library reads values, it does not
      # depend on Active Support.
      def text(value)
        string = value.to_s
        string.empty? ? nil : string
      end
    end
  end
end
