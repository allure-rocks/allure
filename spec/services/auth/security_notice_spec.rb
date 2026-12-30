# frozen_string_literal: true

require "rails_helper"

RSpec.describe Auth::SecurityNotice do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }

  it "enqueues the instant and the device label read at the change" do
    now = Time.zone.parse("2026-12-30 12:00:00")
    Current.user_agent = "Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0"

    travel_to(now) do
      expect { described_class.deliver(user, "password_changed") }
        .to have_enqueued_mail(SecurityMailer, :notice)
        .with(user, "password_changed", at: now, device: "Firefox · Linux")
    end
  ensure
    Current.user_agent = nil
  end
end
