# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Stats::YearPlaces do
  def places(rows, memorable_ids: []) = described_class.call(rows, memorable_ids:)

  def visits(name, ids, kind: "village") = ids.map { [ it, name, kind ] }

  it "ranks by distinct workouts, counting a workout once, and weighs against the first" do
    rows = visits("Home", 1..16) + visits("Near", 1..4) + visits("Once", [ 1, 1 ])

    result = places(rows)

    expect(result.map { [ it.name, it.workouts, it.weight ] })
      .to eq([ [ "Home", 16, 1.0 ], [ "Near", 4, 0.5 ], [ "Once", 1, 0.25 ] ])
    expect(result).to be_frozen
    expect(result).to all(be_frozen)
  end

  it "lifts a summit reached once above the neighbours of the home town" do
    rows = visits("Home", 1..100) + visits("Near", 1..8) + visits("Col", [ 1 ], kind: "pass")

    expect(places(rows).map(&:name)).to eq(%w[Home Col Near])
  end

  it "lifts the places of a memorable outing" do
    rows = visits("Near", [ 1, 2 ]) + visits("Far", [ 3 ])

    expect(places(rows).map(&:name)).to eq(%w[Near Far])
    expect(places(rows, memorable_ids: [ 3 ]).map(&:name)).to eq(%w[Far Near])
  end

  it "merges names differing by case, accents or spacing under the most frequent spelling" do
    rows = visits("Évian", [ 1 ]) + visits("evian", [ 2 ]) + visits("EVIAN ", [ 3, 3 ]) + visits("Évian", [ 4, 5 ])

    expect(places(rows)).to contain_exactly(have_attributes(name: "Évian", workouts: 5, weight: 1.0))
  end

  it "keeps names in other scripts apart" do
    rows = visits("富士山", [ 1 ]) + visits("高尾山", [ 2 ]) + visits("がけ", [ 3 ]) + visits("かけ", [ 4 ])

    expect(places(rows).size).to eq(4)
  end

  it "skips blank names, road numbers, roads and virtual venues" do
    rows = [ "", "  ", "12", "D 982", "N7", "A-3" ].map { [ 1, it, "village" ] }
    rows += [ [ 1, "Route de la Gare", "route" ], [ 1, "Watopia", "virtual_venue" ], [ 1, "Eu", "town" ] ]

    expect(places(rows).map(&:name)).to eq([ "Eu" ])
  end

  it "keeps the first twenty-four, ties by name" do
    rows = (1..30).flat_map { visits(format("Place %02d", 31 - it), [ it ]) }

    expect(places(rows).map(&:name)).to eq((1..24).map { format("Place %02d", it) })
  end

  it "returns nothing when nothing is known" do
    expect(places([])).to eq([])
  end
end
