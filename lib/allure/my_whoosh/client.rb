# frozen_string_literal: true

require "date"
require "time"

module Allure
  module MyWhoosh
    # Reads a MyWhoosh account with an access token (docs/dev/REMOTE-IMPORTS.md):
    # the activity list page by page, and each activity's original FIT or GPX
    # file through the pre-signed URL the API hands back. MyWhoosh documents no
    # public API; these are the endpoints its own web client uses.
    #
    # The list is newest first and carries no date filter, so `#list` walks
    # pages until one reaches past the requested start, ends short, or the cap
    # is hit. Every call raises an `Allure::MyWhoosh::Error` subclass.
    class Client
      ACTIVITIES_PATH = "/v2/rider/profile/activities"
      DOWNLOAD_PATH = "/v2/rider/profile/download-activity-file"
      MAX_PAGES = 50
      MAX_ACTIVITY_BYTES = 32 * 1024 * 1024

      # One activity as the list describes it. `started_at` prefers the
      # listing's `startDatetime`, which carries the wall clock, over the
      # epoch `date`. `distance_m` is the listed kilometres turned into
      # metres, and `raw` keeps the row for the probe and for fields a later
      # slice needs.
      Activity = Data.define(:id, :activity_file_id, :title, :started_at, :duration_s,
                             :distance_m, :sport_type, :route_name, :raw) do
        def initialize(id:, activity_file_id: nil, title: nil, started_at: nil, duration_s: nil,
                       distance_m: nil, sport_type: nil, route_name: nil, raw: nil)
          super
        end
      end

      # One page of the listing.
      Page = Data.define(:activities, :total_pages, :raw)

      attr_reader :access_token

      def initialize(access_token:, whoosh_id: nil, http: nil)
        @access_token = access_token.to_s
        @whoosh_id = whoosh_id&.to_s
        @http = http || Http.new
      end

      # One authenticated listing call proves the token opens the account.
      def verify!
        activities(page: 1)
        true
      end

      def whoosh_id = @whoosh_id

      def activities(page: 1)
        body = post(ACTIVITIES_PATH, { "sortDate" => "DESC", "page" => page.to_i })
        data = body.is_a?(Hash) ? body["data"] : nil
        rows = data.is_a?(Hash) ? data["results"] : nil
        rows = data if rows.nil? && data.is_a?(Array)
        rows = body if rows.nil? && body.is_a?(Array)

        Page.new(
          activities: Array(rows).filter_map { |item| build_activity(item) },
          total_pages: data.is_a?(Hash) ? data["totalPages"]&.to_i : nil,
          raw: body
        )
      end

      # Every activity of `from..to` (dates), newest first. Stops at the first
      # page that reaches past `from`, at an empty page, at the listing's own
      # last page, or at the page cap.
      def list(from:, to:, max_pages: MAX_PAGES)
        collected = []
        page_number = 1
        max_pages.times do
          page = activities(page: page_number)
          break if page.activities.empty?

          collected.concat(page.activities.select do |activity|
            activity.started_at && (from..to).cover?(activity.started_at.to_date)
          end)
          oldest = page.activities.filter_map(&:started_at).min
          break if oldest.nil? || oldest.to_date < from
          break if page.total_pages && page_number >= page.total_pages

          page_number += 1
        end
        collected
      end

      # Downloads the original activity file into `io`, rewinds it and returns
      # it. The API answer carries a pre-signed URL, which `Http` validates
      # before it is fetched. The client does not judge the content: `Allure::ImportFormat`
      # and the importer are the authority on what Allure can read, so an
      # unreadable file fails one entry at import time rather than reading as
      # an outage that retries and blocks the rest of the batch.
      def download_activity_file(activity_file_id, io:)
        file_id = activity_file_id.to_s
        raise Error::NotFound, "the activity carries no file id" if file_id.empty?

        body = post(DOWNLOAD_PATH, { "fileId" => file_id })
        url = download_url(body)
        raise Error::Unavailable, "the download answer carries no URL" unless url

        response = @http.download(url, io:, max_bytes: MAX_ACTIVITY_BYTES)
        raise Error::NotFound, "activity file download: HTTP 404" if response.status == 404
        raise Error::Unavailable, "activity file download: HTTP #{response.status}" unless response.success?

        io.rewind
        io
      rescue ArgumentError => error
        raise Error::NotFound, error.message
      end

      private

      # The pre-signed URL, wherever the answer keeps it: `data` as a string,
      # `data.url`, or a bare `url`. A later shape is accepted literally
      # rather than guessed at.
      def download_url(body)
        return body if body.is_a?(String) && !body.empty?
        return nil unless body.is_a?(Hash)

        data = body["data"]
        url = data.is_a?(Hash) ? (data["url"] || data["downloadUrl"]) : data
        url ||= body["url"] || body["downloadUrl"]
        url.to_s.empty? ? nil : url.to_s
      end

      def post(path, body)
        response = @http.post_api(path, body, headers: {
          "Authorization" => "Bearer #{@access_token}", "Accept" => "application/json"
        })
        check(response, path)
        parsed = response.json
        raise Error::Unavailable, "#{path}: the answer is not JSON" if parsed.nil?

        parsed
      end

      def check(response, path)
        case response.status
        when 200..299 then nil
        when 401, 403 then raise Error::SessionExpired, "#{path}: the access token was refused"
        when 404 then raise Error::NotFound, "#{path}: HTTP 404"
        when 429 then raise Error::RateLimited.new(response.retry_after, "#{path}: HTTP 429")
        else raise Error::Unavailable, "#{path}: HTTP #{response.status}"
        end
      end

      def build_activity(item)
        return nil unless item.is_a?(Hash)

        id = (item["id"] || item["_id"] || item["activityId"])&.to_s
        return nil if id.nil? || id.empty?

        Activity.new(
          id:,
          activity_file_id: (item["activityFileId"] || item["fileId"])&.to_s,
          title: item["title"] || item["name"],
          started_at: parse_start(item),
          duration_s: duration_seconds(item["rideDuration"] || item["duration"]),
          distance_m: item["distance"] && (item["distance"].to_f * 1000),
          sport_type: item["sportType"],
          route_name: item["routeName"],
          raw: item
        )
      end

      # The wall clock the listing declares, in the order the field has taken
      # across builds. An epoch above 10^10 is milliseconds.
      def parse_start(item)
        text = (item["startDatetime"] || item["startDate"]).to_s.strip
        unless text.empty?
          text += "Z" unless text.match?(/(?:Z|[+-]\d{2}:?\d{2})\z/i)
          return Time.iso8601(text).utc
        end
        epoch = item["date"] || item["timestamp"] || item["startTime"] || item["createdAt"]
        return nil if epoch.nil?

        seconds = epoch.to_f
        seconds > 10_000_000_000 ? Time.at(seconds / 1000.0).utc : Time.at(seconds).utc
      rescue ArgumentError
        nil
      end

      # `rideDuration` reads "01:31:54.000"; a number is read as seconds.
      def duration_seconds(value)
        return value.to_f if value.is_a?(Numeric)

        text = value.to_s.strip
        return nil if text.empty?

        parts = text.split(":").map(&:to_f)
        case parts.size
        when 3 then parts[0] * 3600 + parts[1] * 60 + parts[2]
        when 2 then parts[0] * 60 + parts[1]
        else parts.first
        end
      end
    end
  end
end
