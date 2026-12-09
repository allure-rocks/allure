# frozen_string_literal: true

require "rails_helper"

RSpec.describe PowerRecord do
  it "is valid with the factory" do
    expect(build(:power_record)).to be_valid
  end

  it "keeps one record per user, sport and duration" do
    record = create(:power_record)
    duplicate = build(:power_record, user: record.user, sport: record.sport, duration_key: record.duration_key)

    expect(duplicate).not_to be_valid
  end
end
