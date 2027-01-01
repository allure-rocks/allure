# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Stats::ReferenceComparisons do
  let(:catalogues) { [ described_class::DISTANCES, described_class::ELEVATIONS ] }
  let(:references) { catalogues.flatten }

  describe "the catalogues" do
    it "holds at least twenty distances and twelve elevations" do
      expect(described_class::DISTANCES.size).to be >= 20
      expect(described_class::ELEVATIONS.size).to be >= 12
    end

    it "spans from a few kilometres to the Moon and from a monument to the edge of space" do
      expect(described_class::DISTANCES.map(&:meters).minmax).to eq([ 7_845.0, 384_400_000.0 ])
      expect(described_class::ELEVATIONS.map(&:meters).minmax).to eq([ 49.5, 100_000.0 ])
    end

    it "is ordered, finite and unique" do
      catalogues.each do |catalogue|
        meters = catalogue.map(&:meters)

        expect(meters).to eq(meters.sort)
        expect(meters).to all(be_finite.and(be_positive))
      end
      expect(references.map(&:key)).to eq(references.map(&:key).uniq)
    end

    it "leaves no total in a gap between two references" do
      catalogues.each do |catalogue|
        catalogue.each_cons(2) do |smaller, larger|
          expect(larger.meters / smaller.meters).to be <= described_class::PLEASANT_RATIOS.end
        end
      end
    end

    it "has a subject for every reference and every sentence for every kind, in every locale" do
      User::LOCALES.each do |locale|
        subjects = I18n.t("year_review.references.subjects", locale:)
        patterns = I18n.t("year_review.references.patterns", locale:)

        expect([ locale, subjects.keys ]).to match([ locale, match_array(references.map(&:key)) ])
        expect([ locale, patterns.keys ]).to match([ locale, match_array(references.map(&:kind).uniq) ])
        expect(patterns.values.map(&:keys)).to all(match_array(%i[share almost_once once over_once twice multiple]))
        expect(I18n.t("year_review.references.times.whole", locale:).size).to eq(9)
      end
    end

    # The stored journeys against the cities they claim to join.
    it "measures each journey as the great circle between its two cities" do
      cities = {
        london: [ 51.5074, -0.1278 ], paris: [ 48.8566, 2.3522 ], edinburgh: [ 55.9533, -3.1883 ],
        rio: [ -22.9068, -43.1729 ], sao_paulo: [ -23.5505, -46.6333 ], tokyo: [ 35.6895, 139.6917 ],
        osaka: [ 34.6937, 135.5023 ], nairobi: [ -1.2921, 36.8219 ], mombasa: [ -4.0435, 39.6682 ],
        sydney: [ -33.8688, 151.2093 ], melbourne: [ -37.8136, 144.9631 ], berlin: [ 52.52, 13.405 ],
        santiago: [ -33.4489, -70.6693 ], buenos_aires: [ -34.6037, -58.3816 ], delhi: [ 28.6139, 77.209 ],
        mumbai: [ 19.076, 72.8777 ], new_york: [ 40.7128, -74.006 ], los_angeles: [ 34.0522, -118.2437 ],
        cairo: [ 30.0444, 31.2357 ], cape_town: [ -33.9249, 18.4241 ]
      }
      journeys = {
        london_paris: %i[london paris], rio_sao_paulo: %i[rio sao_paulo], tokyo_osaka: %i[tokyo osaka],
        nairobi_mombasa: %i[nairobi mombasa], london_edinburgh: %i[london edinburgh],
        sydney_melbourne: %i[sydney melbourne], paris_berlin: %i[paris berlin],
        santiago_buenos_aires: %i[santiago buenos_aires], delhi_mumbai: %i[delhi mumbai],
        new_york_los_angeles: %i[new_york los_angeles], london_new_york: %i[london new_york],
        cairo_cape_town: %i[cairo cape_town], london_sydney: %i[london sydney]
      }
      great_circle = lambda do |from, to|
        lat1, lon1, lat2, lon2 = [ *cities.fetch(from), *cities.fetch(to) ].map { it * Math::PI / 180 }
        chord = Math.sin((lat2 - lat1) / 2)**2 + Math.cos(lat1) * Math.cos(lat2) * Math.sin((lon2 - lon1) / 2)**2
        2 * 6_371_008.8 * Math.asin(Math.sqrt(chord))
      end
      stored = described_class::DISTANCES.select { it.kind == :journey }

      expect(stored.map(&:key)).to match_array(journeys.keys)
      stored.each do |reference|
        expect([ reference.key, reference.meters ])
          .to match([ reference.key, be_within(1_000).of(great_circle.call(*journeys.fetch(reference.key))) ])
      end
    end
  end

  describe "selection" do
    it "keeps every ratio between one and twelve inside the catalogue's reach" do
      { distance: [ 7_845, 384_400_000 ], elevation: [ 49.5, 100_000 ] }.each do |metric, (smallest, largest)|
        value = smallest.to_f
        while value <= largest * 12
          comparison = described_class.public_send(metric, value, seed: "7:2026")

          expect(comparison.ratio).to be_between(1.0, 12.0)
          expect(comparison.ratio).to eq(value / comparison.reference_meters)
          value *= 1.07
        end
      end
    end

    # Literal picks: the same in every process, on every machine and release.
    it "picks deterministically from the seed" do
      expect(described_class.distance(1_000_000, seed: "42:2026")).to have_attributes(
        key: :london_paris, reference_meters: 344_000.0, ratio: 1_000_000 / 344_000.0
      )
      expect(described_class.distance(1_000_000, seed: "42:2025").key).to eq(:nairobi_mombasa)
      expect(described_class.distance(1_000_000, seed: "43:2026").key).to eq(:tokyo_osaka)
      expect(described_class.elevation(10_000, seed: "42:2026").key).to eq(:zugspitze)
    end

    it "varies across accounts and reaches every reference in the window" do
      window = described_class::DISTANCES.select { (1_000_000 / it.meters).between?(1, 12) }.map(&:key)
      picks = (1..200).map { described_class.distance(1_000_000, seed: "#{it}:2026").key }

      expect(picks.uniq).to match_array(window)
      expect(picks.tally.values.max).to be < 50
    end

    it "usually changes from one year of an account to the next" do
      changed = (1..100).count do
        described_class.distance(1_000_000, seed: "#{it}:2025").key !=
          described_class.distance(1_000_000, seed: "#{it}:2026").key
      end

      expect(changed).to be > 75
    end

    it "keeps its reference while a live total grows within the same window" do
      window = ->(value) { described_class::DISTANCES.select { (value / it.meters).between?(1, 12) } }
      expect(window.call(1_000_000.0)).to eq(window.call(1_030_000.0))

      (1..50).each do |account|
        seed = "#{account}:2026"
        expect(described_class.distance(1_030_000, seed:).key).to eq(described_class.distance(1_000_000, seed:).key)
      end
    end

    it "includes both bounds of the window" do
      marathon = 42_195.0
      smallest = described_class::ELEVATIONS.first.meters

      expect(described_class.elevation(smallest, seed: "1:2026")).to have_attributes(key: :arc_de_triomphe, ratio: 1.0)
      picks = (1..200).map { described_class.distance(marathon, seed: "#{it}:2026").key }
      expect(picks).to include(:marathon)
      expect((1..200).map { described_class.distance(marathon * 12, seed: "#{it}:2026").key }).to include(:marathon)
    end

    it "falls back to the smallest reference below it and to the largest far above it" do
      expect(described_class.distance(0, seed: "1:2026")).to have_attributes(key: :oresund_bridge, ratio: 0.0)
      expect(described_class.distance(2_000, seed: "1:2026").key).to eq(:oresund_bridge)
      expect(described_class.elevation(20, seed: "1:2026").key).to eq(:arc_de_triomphe)
      expect(described_class.distance(1e11, seed: "1:2026").key).to eq(:earth_moon)
      expect(described_class.elevation(2_000_000, seed: "1:2026")).to have_attributes(key: :karman_line, ratio: 20.0)
    end

    it "returns a frozen comparison" do
      expect(described_class.distance(1_000_000, seed: "1:2026")).to be_frozen
    end

    it "rejects a negative or non-finite total" do
      expect { described_class.distance(-1, seed: "1:2026") }.to raise_error(ArgumentError)
      expect { described_class.elevation(Float::INFINITY, seed: "1:2026") }.to raise_error(ArgumentError)
      expect { described_class.elevation(Float::NAN, seed: "1:2026") }.to raise_error(ArgumentError)
    end
  end
end
