# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Insights::YearHighlights do
  def fact(id, weight: 50, workout_ids: [])
    Allure::Insights::YearFact.new(id:, kind: id.split(":").first, display: id, value: 1, workout_ids:, weight:)
  end

  def told(facts, **options) = described_class.call(facts, **options).transform_values(&:id)

  it "gives each screen its heaviest fact, never one twice, and the recap the heaviest left" do
    facts = [ fact("milestone:running", weight: 96), fact("proportion:distance", weight: 80),
              fact("company:top", weight: 88), fact("first:sport:1", weight: 82), fact("peak:sports", weight: 77) ]

    expect(told(facts)).to eq("distance" => "milestone:running", "time" => "peak:sports",
                              "sports" => "first:sport:1", "outing" => "company:top", "recap" => "proportion:distance")
  end

  it "says nothing on a screen with nothing notable, and nothing on the opening" do
    expect(told([])).to eq({})
    expect(told([ fact("month:distance") ])).to eq("months" => "month:distance")
  end

  it "keeps to the screens the story has" do
    facts = [ fact("progression:speed"), fact("first:sport:1") ]

    expect(told(facts, screens: %w[sports recap])).to eq("sports" => "first:sport:1", "recap" => "progression:speed")
    expect(told(facts, screens: %w[distance])).to eq({})
  end

  it "does not repeat the outing of the year as a busiest day" do
    day = fact("peak:day", workout_ids: [ 7 ])

    expect(told([ day ], outing_id: 7)).to eq({})
    expect(told([ day ], outing_id: 8)).to eq("time" => "peak:day")
    expect(told([ fact("peak:day", workout_ids: [ 7, 9 ]) ], outing_id: 7)).to eq("time" => "peak:day")
  end
end
