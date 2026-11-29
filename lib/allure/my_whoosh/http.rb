# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "time"
require "uri"

module Allure
  module MyWhoosh
    # A small HTTPS client for MyWhoosh's web API (docs/dev/REMOTE-IMPORTS.md):
    # `services.mywhoosh.com` for the sign-in and `service14.mywhoosh.com` for
    # the activity list and the file pointer, which answers a pre-signed URL
    # the FIT itself is read from. MyWhoosh documents no public API; these are
    # the endpoints its own web client uses.
    #
    # Only HTTPS is spoken, redirects are never followed, every JSON body is
    # bounded, and requests are spaced by `min_interval`. The pre-signed URL is
    # checked before it is fetched: HTTPS, no user information, no unusual
    # port, and no literal address in a private range, so a hostile answer can
    # never turn the download into a request to this instance's network.
    # Framework independent.
    class Http
      LOGIN_HOST = "services.mywhoosh.com"
      LOGIN_BASE_URL = "https://#{LOGIN_HOST}".freeze
      API_HOST = "service14.mywhoosh.com"
      API_BASE_URL = "https://#{API_HOST}".freeze
      USER_AGENT = "Allure remote import (+https://allure.rocks)"

      Response = Data.define(:status, :body, :retry_after) do
        def success? = status.between?(200, 299)

        # Parsed JSON, or nil when the body is not JSON.
        def json
          JSON.parse(body)
        rescue JSON::ParserError
          nil
        end
      end

      OPEN_TIMEOUT = 5
      READ_TIMEOUT = 60
      MAX_BODY_BYTES = 1024 * 1024
      MIN_INTERVAL = 1.0
      TRANSPORT_ERRORS = [
        IOError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError,
        Net::HTTPBadResponse, Net::ProtocolError, EOFError
      ].freeze

      # Hosts a mobile client may be sent to: a literal IP is never one, and a
      # single-label name (a Compose service, a machine name) neither.
      PRIVATE_HOST_PATTERN = /\A(?:localhost|.*\.local|.*\.internal)\z/i
      PRIVATE_ADDRESS_PATTERN = /\A(?:0\.|10\.|127\.|169\.254\.|192\.168\.|172\.(?:1[6-9]|2\d|3[01])\.|\[?::1\]?|\[?f[cd])/i

      attr_reader :user_agent

      def initialize(user_agent: USER_AGENT, min_interval: MIN_INTERVAL,
                     sleeper: ->(seconds) { sleep(seconds) },
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @user_agent = user_agent
        @min_interval = min_interval
        @sleeper = sleeper
        @clock = clock
        @last_request_at = nil
      end

      def post_login(path, body, headers: {})
        post(LOGIN_BASE_URL, LOGIN_HOST, path, body, headers)
      end

      def post_api(path, body, headers: {})
        post(API_BASE_URL, API_HOST, path, body, headers)
      end

      # Streams a successful body into `io`, up to `max_bytes`.
      def download(url, io:, max_bytes:)
        uri = build_download_uri(url)
        perform(Net::HTTP::Get.new(uri), uri, {}, sink: io, max_bytes:)
      end

      private

      def post(base_url, host, path, body, headers)
        uri = URI.join(base_url, path)
        raise ArgumentError, "#{host} requests must use HTTPS" unless uri.is_a?(URI::HTTPS)
        raise ArgumentError, "host #{uri.host} is not #{host}" unless uri.host.to_s.downcase == host

        request = Net::HTTP::Post.new(uri)
        request.body = JSON.generate(body)
        request["Content-Type"] = "application/json"
        perform(request, uri, headers)
      end

      def build_download_uri(url)
        uri = URI(url.to_s)
        raise ArgumentError, "the file pointer is not an HTTPS URL" unless uri.is_a?(URI::HTTPS)
        raise ArgumentError, "the file pointer carries user information" if uri.userinfo
        raise ArgumentError, "the file pointer uses port #{uri.port}" unless uri.port == URI::HTTPS::DEFAULT_PORT

        host = uri.host.to_s.downcase
        if host.empty? || PRIVATE_HOST_PATTERN.match?(host) || PRIVATE_ADDRESS_PATTERN.match?(host)
          raise ArgumentError, "the file pointer names a private host"
        end

        uri
      end

      def perform(request, uri, headers, sink: nil, max_bytes: MAX_BODY_BYTES)
        throttle
        request["User-Agent"] = @user_agent
        request["Accept-Language"] = "en"
        headers.each { |name, value| request[name] = value }

        Net::HTTP.start(uri.hostname, uri.port, use_ssl: true,
                        open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
          http.request(request) do |response|
            body = read_body(response, sink:, max_bytes:)
            return Response.new(status: response.code.to_i, body:,
                                retry_after: retry_after(response))
          end
        end
      rescue Error
        raise
      rescue *TRANSPORT_ERRORS => error
        raise Error::Unavailable, "#{uri.host}: #{error.class.name}"
      end

      def throttle
        now = @clock.call
        wait = @last_request_at && (@min_interval - (now - @last_request_at))
        @sleeper.call(wait) if wait&.positive?
        @last_request_at = @clock.call
      end

      def read_body(response, sink:, max_bytes:)
        stream_to = sink && response.code.to_i.between?(200, 299) ? sink : nil
        limit = stream_to ? max_bytes : MAX_BODY_BYTES
        body = +""
        total = 0
        response.read_body do |chunk|
          total += chunk.bytesize
          raise Error::Unavailable, "response exceeds #{limit} bytes" if total > limit

          stream_to ? stream_to.write(chunk) : body << chunk
        end
        body
      end

      def retry_after(response)
        value = response["retry-after"].to_s.strip
        return nil if value.empty?
        return value.to_i if value.match?(/\A\d+\z/)

        [ Time.httpdate(value) - Time.now, 0 ].max.round
      rescue ArgumentError
        nil
      end
    end
  end
end
