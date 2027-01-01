# frozen_string_literal: true

require "rails_helper"

RSpec.describe Stats::YearHighlights do
  let(:user) { create(:user, time_zone: "Europe/Paris") }

  def highlights(**options)
    described_class.new(user:, year: 2025, today: Date.new(2026, 3, 1), **options).call
  end

  it "gives the screens of the story their facts, in the reader's language" do
    create_notable_year(user)

    result = highlights(locale: :en)

    expect(result.keys).to eq([ "elevation" ])
    expect(result["elevation"].id).to eq("proportion:ascent")
    expect(result["elevation"].display).to start_with("One outing")
    expect(highlights["elevation"].display).to include("1er mars")
  end

  it "tells nothing about another account's year" do
    create_notable_year(create(:user))

    expect(highlights).to eq({})
  end
end
