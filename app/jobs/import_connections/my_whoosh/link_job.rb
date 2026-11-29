# frozen_string_literal: true

module ImportConnections
  module MyWhoosh
    # Signs in to MyWhoosh's web API once with the password a pending link
    # holds (docs/dev/REMOTE-IMPORTS.md) and keeps only the access token, the
    # device id and the WhooshId. MyWhoosh approves a new device by e-mail
    # (release 6.3) before it answers with a token: that branch returns the
    # connection to its previous state with a message asking for the approval,
    # and the owner submits the password again, which proves the password once
    # more. The password is wiped before the request and never kept. Never
    # retried.
    class LinkJob < ApplicationJob
      queue_as :remote_imports

      limits_concurrency key: ->(connection, **) { "link-#{connection.id}" }, duration: 10.minutes

      REASONS = {
        Allure::MyWhoosh::Error::InvalidCredentials => "invalid_credentials",
        Allure::MyWhoosh::Error::RateLimited => "rate_limited",
        Allure::MyWhoosh::Error::Unavailable => "unavailable"
      }.freeze

      def perform(connection, session: nil)
        I18n.with_locale(connection.user.locale) do
          @connection = connection
          @linking = ImportConnections::Linking.new(connection)
          @session = session || Allure::MyWhoosh::Auth.new
          run
        end
      end

      private

      def run
        return unless @connection.reload.status == "pending"
        return @connection.with_lock { @linking.expire_stale! } if @connection.pending_expired?

        email = @connection.credential(:pending_email)
        password = @connection.credential(:pending_password)
        device_id = @connection.credential(:device_id).presence || SecureRandom.uuid
        @connection.update!(
          credentials: @connection.credentials.to_h.except("pending_password").merge("device_id" => device_id)
        )
        raise Allure::MyWhoosh::Error::InvalidCredentials, "no pending password" if password.blank?

        tokens = @session.sign_in(email:, password:, device_id:)
        finish(tokens, email)
      rescue Allure::MyWhoosh::Error::DeviceApproval => error
        await_approval(device_id: error.payload.to_h["DeviceId"].to_s.presence || device_id)
      rescue Allure::MyWhoosh::Error => error
        @connection.with_lock { @linking.reset!(REASONS.fetch(error.class, "unavailable")) }
      rescue StandardError => error
        @connection.with_lock { @linking.reset!("unavailable") }
        Rails.error.report(error, handled: true, context: { component: self.class.name, connection_id: @connection.id })
      end

      # The account is right but the device is not trusted yet: MyWhoosh mailed
      # a link. The connection returns to its previous state with the message,
      # and keeps the device id the answer names, so the member approves that
      # device and submits the password again.
      def await_approval(device_id:)
        @connection.with_lock do
          @linking.reset!(nil)
          @connection.update!(
            credentials: @connection.credentials.to_h.merge("device_id" => device_id),
            last_sync_error: I18n.t("settings.connections.my_whoosh.errors.device_approval")
          )
        end
      end

      def finish(tokens, email)
        @connection.update!(
          status: "linked",
          linked_at: Time.current,
          revoked_at: nil,
          pending_expires_at: nil,
          last_sync_error: nil,
          token_expires_at: tokens.expires_at,
          external_account_id: tokens.whoosh_id.to_s.presence,
          external_account_name: email,
          credentials: {
            "access_token" => tokens.access_token,
            "device_id" => tokens.device_id.presence || @connection.credential(:device_id),
            "whoosh_id" => tokens.whoosh_id.to_s.presence
          }.compact
        )
        Notifications::Withdraw.new(user: @connection.user, subject: @connection).call!
        verify
        resume_interrupted_batches if @connection.reload.linked?
      end

      # One authenticated listing call proves the token opens the account.
      def verify
        Providers.for(@connection).verify!
      rescue Allure::RemoteImports::Error::AuthError
        Expiry.new(@connection).call
      rescue Allure::RemoteImports::Error
        nil
      end

      # A token that died mid-batch leaves its entries queued; the reconnection
      # resumes every one of them (docs/dev/REMOTE-IMPORTS.md).
      def resume_interrupted_batches
        @connection.interrupted_batches.find_each do |batch|
          Workouts::RemoteImportBatchJob.perform_later(batch)
        end
      end
    end
  end
end
