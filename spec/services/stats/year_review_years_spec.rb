# frozen_string_literal: true

require "rails_helper"

RSpec.describe Stats::YearReviewYears do
  let(:user) { create(:user, time_zone: "Europe/Paris") }

  def queries
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION CACHE].include?(payload[:name]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end

  def promoted(today) = described_class.new(user:, today:).promoted

  it "costs the hub one query in December and January, and none otherwise" do
    create(:workout, user:, sport: catalog_sport("running"), started_at: Time.utc(2026, 5, 1, 10))

    expect(queries { expect(promoted(Date.new(2026, 12, 15))).to eq(2026) }).to eq(1)
    expect(queries { expect(promoted(Date.new(2027, 1, 15))).to eq(2026) }).to eq(1)
    expect(queries { expect(promoted(Date.new(2026, 11, 15))).to be_nil }).to eq(0)
  end

  it "lists years in one query" do
    create(:workout, user:, sport: catalog_sport("running"), started_at: Time.utc(2026, 5, 1, 10))
    years = described_class.new(user:, today: Date.new(2027, 1, 15))

    expect(queries { expect(years.call).to eq([ 2026 ]) }).to eq(1)
  end
end
