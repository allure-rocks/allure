# frozen_string_literal: true

require "rails_helper"

RSpec.describe SecurityMailer do
  User::LOCALES.each do |locale|
    context "in #{locale}" do
      let(:user) { create(:user, locale:, time_zone: "Europe/Paris") }
      let(:at) { Time.utc(2026, 12, 30, 12, 0, 0) }

      it "renders every event with its subject and body" do
        described_class::EVENTS.each do |event|
          mail = described_class.notice(user, event, at:, device: "Firefox · Linux",
                                        provider: "Example", token_name: "Dashboard", remaining: 2).message
          subject = I18n.t("security_mailer.notice.subjects.#{event}", provider: "Example", token: "Dashboard", locale:)
          body = I18n.t("security_mailer.notice.bodies.#{event}", provider: "Example", token: "Dashboard", locale:)

          expect(mail.subject).to eq(subject)
          expect(mail.text_part.body.to_s).to include(body)
          expect(mail.html_part.body.to_s).to include(ERB::Util.html_escape(body))
        end
      end

      it "uses the account's zone and includes the device only when known" do
        mail = described_class.notice(user, "password_changed", at:, device: "Firefox · Linux").message
        date = I18n.l(at.in_time_zone(user.time_zone), format: :long, locale:)
        when_text = I18n.t("security_mailer.notice.when", date:, locale:)
        device_text = I18n.t("security_mailer.notice.device", device: "Firefox · Linux", locale:)

        expect(mail.text_part.body.to_s).to include(when_text, device_text)
        expect(mail.html_part.body.to_s).to include(ERB::Util.html_escape(when_text), ERB::Util.html_escape(device_text))
        expect(mail.text_part.body.to_s).not_to include(I18n.l(at, format: :long, locale:))

        without_device = described_class.notice(user, "password_changed", at:, device: nil).message
        [ without_device.text_part.body.to_s, without_device.html_part.body.to_s ].each do |body|
          expect(body).not_to include(ERB::Util.html_escape(device_text))
        end
      end

      it "links password changes to the password request and other events to security settings" do
        changed = described_class.notice(user, "password_changed", at:).message
        [ changed.text_part.body.to_s, changed.html_part.body.to_s ].each do |body|
          expect(body).to include("/passwords/new")
          expect(body).not_to include("/settings/security")
        end

        other = described_class.notice(user, "totp_enrolled", at:).message
        [ other.text_part.body.to_s, other.html_part.body.to_s ].each do |body|
          expect(body).to include("/settings/security")
          expect(body).not_to include("/passwords/new")
        end
      end
    end
  end
end
