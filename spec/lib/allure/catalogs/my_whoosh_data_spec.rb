# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Catalogs::MyWhooshData do
  subject(:document) { described_class.document(geojson:, manifest:) }

  let(:manifest) do
    {
      "version" => "0.2.0",
      "worlds" => [
        { "slug" => "fit-world", "method" => "fit" },
        { "slug" => "strava-world", "method" => "strava" },
        { "slug" => "provisional-world", "method" => "provisional" }
      ]
    }
  end
  let(:geojson) do
    {
      "type" => "FeatureCollection",
      "features" => [
        feature(key: "segments/z", world: "fit-world", kind: "segment", coordinates: [
          [ 2.123456789, 1.123456789, 10.04 ],
          [ 2.123457789, 1.123457789, 20.04 ],
          [ 2.123467789, 1.123467789, 30.04 ]
        ]),
        feature(key: "routes/b", world: "strava-world", sport: "running_virtual",
                coordinates: [ [ 3.0, 4.0 ], [ 3.001, 4.001 ] ]),
        feature(key: "routes/a", world: "fit-world", sport: "cycling",
                coordinates: [ [ 5.0, 6.0 ], [ 5.001, 6.001 ] ]),
        feature(key: "routes/event", world: "fit-world", event_only: true),
        feature(key: "routes/provisional", world: "provisional-world"),
        feature(key: "routes/short", world: "fit-world", coordinates: [ [ 7.0, 8.0 ] ])
      ]
    }
  end

  def feature(key:, world:, kind: "route", sport: "cycling_virtual", event_only: false,
              coordinates: [ [ 0.0, 0.0 ], [ 0.001, 0.001 ] ])
    {
      "type" => "Feature",
      "geometry" => { "type" => "LineString", "coordinates" => coordinates },
      "properties" => {
        "key" => key, "name" => "Name #{key}", "kind" => kind, "sport" => sport,
        "world" => world, "event_only" => event_only
      }
    }
  end

  it "builds the catalog metadata from the pinned manifest" do
    expect(document).to include(
      "key" => "my_whoosh", "name" => "MyWhoosh", "description" => nil,
      "platform" => "my_whoosh", "attribution" => "© MyWhoosh",
      "license" => "Proprietary, redistributed by permission",
      "source_url" => nil, "data_version" => "0.2.0"
    )
  end

  it "keeps only calibrated, non-event lines with two points and sorts them by key" do
    expect(document["courses"].map { |course| course["key"] }).to eq(%w[routes/a routes/b segments/z])
    expect(document["courses"].map { |course| course["name"] }).to eq(
      [ "Name routes/a", "Name routes/b", "Name segments/z" ]
    )
  end

  it "preserves longitude/latitude order and simplifies coordinates and altitudes together" do
    segment = document["courses"].find { |course| course["key"] == "segments/z" }
    route = document["courses"].find { |course| course["key"] == "routes/b" }

    expect(segment["coordinates"]).to eq([ [ 2.123457, 1.123457 ], [ 2.123468, 1.123468 ] ])
    expect(segment["elevations"]).to eq([ 10.0, 30.0 ])
    expect(route["coordinates"]).to eq([ [ 3.0, 4.0 ], [ 3.001, 4.001 ] ])
    expect(route["elevations"]).to eq([ nil, nil ])
  end

  it "maps kinds and accepts only the two virtual sport slugs" do
    courses = document["courses"].index_by { |course| course["key"] }

    expect(courses["segments/z"]).to include("kind" => "segment", "sport" => "cycling_virtual")
    expect(courses["routes/b"]).to include("kind" => "route", "sport" => "running_virtual")
    expect(courses["routes/a"]).to include("kind" => "route", "sport" => nil)
  end

  it "raises FormatError for malformed input" do
    malformed = geojson.deep_dup
    malformed["features"].first["geometry"]["coordinates"].first[2] = "altitude"

    expect { described_class.document(geojson: malformed, manifest:) }
      .to raise_error(described_class::FormatError, /malformed coordinate/)
    expect { described_class.document(geojson: { "features" => {} }, manifest:) }
      .to raise_error(described_class::FormatError, /missing array features/)
  end
end
