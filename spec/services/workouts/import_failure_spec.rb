# frozen_string_literal: true

require "rails_helper"

RSpec.describe Workouts::ImportFailure do
  let(:batch) { create(:workout_import_batch, user: create(:user, locale: "en")) }

  def reason(error) = described_class.reason(error, batch:, component: "spec", reraised: true)

  it "keeps the message of an error written for the member" do
    [ Workouts::ArchiveReader::Error, Workouts::StravaArchiveManualEntry::Unreadable ].each do |type|
      expect(reason(type.new("déjà traduit"))).to eq("déjà traduit")
    end
  end

  it "still answers when logging fails" do
    allow(Rails.logger).to receive(:warn).and_raise(IOError, "closed stream")

    expect(reason(RuntimeError.new("boom"))).to eq("an unexpected error occurred. Try again later.")
  end
end
