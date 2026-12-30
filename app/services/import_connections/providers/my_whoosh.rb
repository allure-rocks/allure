# frozen_string_literal: true

require "tempfile"

module ImportConnections
  module Providers
    # The MyWhoosh adapter (docs/dev/REMOTE-IMPORTS.md) over the pure
    # `Allure::MyWhoosh::Client`. The connection holds an access token MyWhoosh
    # issues for a trusted device, good for about fifteen days and not
    # refreshable — the probe found no working refresh endpoint — so the token
    # is kept until it ends and the owner reconnects then. The listing declares
    # the virtual sport, so neither equipment nor a fallback sport exists. The
    # original may be FIT or GPX; its content determines the stored extension.
    # The listing carries the activity's file id, kept in the entry's provider
    # metadata so the fetch needs no extra API call.
    class MyWhoosh
      RATE_LIMIT_PAUSE = 15.minutes
      TITLE_LENGTH = 255
      # A ride MyWhoosh is still writing: the API lists it from the start, with
      # no activity file yet, and its name and file settle only once it ends.
      # An activity is listed only when it carries a file and its declared end
      # has passed this window, so a later sync never mistakes the settled one
      # for a duplicate.
      SETTLE = 10.minutes
      SPORT_HINTS = {
        "cycling" => "cycling_virtual",
        "running" => "running_virtual"
      }.freeze

      def initialize(connection)
        @connection = connection
      end

      def list(from:, to:)
        rows = call { client.list(from: from.utc.to_date, to: to.utc.to_date) }
        now = Time.current
        rows.filter_map do |row|
          # No file id means the game has not finished writing the activity.
          next if row.activity_file_id.blank?
          next if unsettled?(row, ended_at(row), now)

          Allure::RemoteImports::RemoteActivity.new(
            external_id: row.id,
            name: row.title&.truncate(TITLE_LENGTH),
            started_at: row.started_at,
            ended_at: ended_at(row),
            sport_hint: SPORT_HINTS[row.sport_type.to_s.downcase],
            geometry: true,
            manual: false,
            provider_metadata: { "file_id" => row.activity_file_id }
          )
        end
      end

      def fetch(activity)
        file = Tempfile.new([ "my-whoosh-#{activity.external_id}", ".bin" ], binmode: true)
        call { client.download_activity_file(file_id(activity), io: file) }
        format = Allure::ImportFormat.detect(file)
        # Unrecognised content still gets a name the importer accepts, so
        # the importer is the one that refuses it: only that entry fails, and
        # the batch goes on instead of reading the refusal as an outage.
        extension = format&.extension || Allure::ImportFormat::FIT.extension
        # A FIT names its virtual sport itself; any other format leans on the
        # listing's sport hint. When the listing named a sport Allure does not
        # know, the file's own signal (a GPX <type>cycling</type>) would file
        # a virtual ride as a real-world one.
        if format && format != Allure::ImportFormat::FIT && activity.sport_hint.blank?
          raise Allure::RemoteImports::Error::UnsupportedSport,
                "the listing named a sport Allure does not know for a #{format.key} original"
        end

        Allure::RemoteImports::FetchedActivity.new(
          io: file, filename: "my-whoosh-#{activity.external_id}#{extension}",
          title: activity.name.presence, declared_sport: activity.sport_hint,
          device_name: Allure::Virtual::Platforms.fetch("my_whoosh").name
        )
      rescue ArgumentError => error
        file&.close!
        raise Allure::RemoteImports::Error::NotFound, error.message
      rescue StandardError
        file&.close!
        raise
      end

      def equipment = []

      # MyWhoosh publishes no photo endpoint: the game keeps only the original
      # activity file.
      def photos(_activity) = Allure::RemoteImports::PhotoSet.new

      # No sign-out endpoint is known; the token dies on its own within
      # fifteen days, so unlinking only forgets it.
      def deauthorize! = nil

      # One authenticated listing call proves the token opens the account.
      def verify!
        call { client.verify! }
        true
      end

      private

      # The end the listing declares, when it declares a duration.
      def ended_at(row)
        return nil if row.started_at.nil? || row.duration_s.nil?

        row.started_at + row.duration_s
      end

      # An activity inside the settle window: MyWhoosh may still be writing its
      # file and its name. A row with no duration is settled once it started
      # long enough ago.
      def unsettled?(row, ended_at, now)
        return false if row.started_at.nil?

        horizon = now - SETTLE
        return true if row.started_at > horizon

        ended_at.present? && ended_at > horizon
      end

      def file_id(activity)
        value = activity.provider_metadata.to_h.transform_keys(&:to_s)["file_id"]
        raise Allure::RemoteImports::Error::NotFound, "the listing carries no file id" if value.blank?

        value.to_s
      end

      def client
        @client ||= begin
          token = @connection.credential(:access_token)
          if token.blank?
            raise Allure::RemoteImports::Error::AuthError, "no MyWhoosh access token"
          end

          Allure::MyWhoosh::Client.new(access_token: token, whoosh_id: @connection.credential(:whoosh_id))
        end
      end

      def call
        yield
      rescue Allure::MyWhoosh::Error::SessionExpired, Allure::MyWhoosh::Error::InvalidCredentials,
             Allure::MyWhoosh::Error::DeviceApproval => error
        raise Allure::RemoteImports::Error::AuthError, error.message
      rescue Allure::MyWhoosh::Error::RateLimited => error
        raise Allure::RemoteImports::Error::RateLimited.new(error.message, retry_at: RATE_LIMIT_PAUSE.from_now)
      rescue Allure::MyWhoosh::Error::NotFound => error
        raise Allure::RemoteImports::Error::NotFound, error.message
      rescue Allure::MyWhoosh::Error => error
        raise Allure::RemoteImports::Error::Unavailable, error.message
      end
    end
  end
end
