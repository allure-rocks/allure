# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Courses::FileReader do
  def read(data, filename)
    described_class.read(StringIO.new(data), filename:)
  end

  def gpx_parts(parts)
    segments = parts.map do |part|
      points = part.map { |longitude, latitude| %(<trkpt lon="#{longitude}" lat="#{latitude}"/>) }.join
      "<trkseg>#{points}</trkseg>"
    end.join
    <<~GPX
      <?xml version="1.0" encoding="UTF-8"?>
      <gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>Joined</name>#{segments}</trk>
      </gpx>
    GPX
  end

  let(:gpx) do
    <<~GPX
      <?xml version="1.0" encoding="UTF-8"?>
      <gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
        <metadata><name>Club climbs</name></metadata>
        <trk>
          <name>Col de la Croix</name>
          <trkseg>
            <trkpt lat="45.0710" lon="6.4074"><ele>100</ele></trkpt>
            <trkpt lat="45.0728" lon="6.4092"><ele>112</ele></trkpt>
          </trkseg>
        </trk>
        <rte>
          <name>Boucle du lac</name>
          <rtept lat="45.1" lon="6.5"></rtept>
          <rtept lat="45.11" lon="6.51"></rtept>
        </rte>
        <trk>
          <name>Coupée</name>
          <trkseg><trkpt lat="45" lon="6"/><trkpt lat="45.01" lon="6"/></trkseg>
          <trkseg><trkpt lat="45.02" lon="6"/><trkpt lat="45.03" lon="6"/></trkseg>
        </trk>
      </gpx>
    GPX
  end

  it "reads each GPX track and route as one course, in [longitude, latitude] order" do
    result = read(gpx, "climbs.gpx")

    expect(result.courses.map(&:name)).to eq([ "Col de la Croix", "Boucle du lac" ])
    croix = result.courses.first
    expect(croix.coordinates).to eq([ [ 6.4074, 45.071 ], [ 6.4092, 45.0728 ] ])
    expect(croix.elevations).to eq([ 100.0, 112.0 ])
    expect(croix.key).to eq("col-de-la-croix")
    expect(result.rejections.map(&:reason)).to eq([ "multiple_parts" ])
  end

  it "joins an exact junction without repeating its point" do
    first = [ 6.0, 45.0 ]
    junction = [ 6.001, 45.0 ]
    last = [ 6.002, 45.0 ]

    result = read(gpx_parts([ [ first, junction ], [ junction, last ] ]), "joined.gpx")

    expect(result.rejections).to be_empty
    expect(result.courses.sole.coordinates).to eq([ first, junction, last ])
  end

  it "joins a junction a few metres apart" do
    first = [ 6.0, 45.0 ]
    junction = [ 6.001, 45.0 ]
    snapped = [ 6.00103, 45.0 ]
    last = [ 6.002, 45.0 ]

    result = read(gpx_parts([ [ first, junction ], [ snapped, last ] ]), "joined.gpx")

    expect(result.rejections).to be_empty
    expect(result.courses.sole.coordinates).to eq([ first, junction, snapped, last ])
  end

  it "still refuses a larger gap" do
    result = read(gpx_parts([ [ [ 6.0, 45.0 ], [ 6.001, 45.0 ] ], [ [ 6.002, 45.0 ], [ 6.003, 45.0 ] ] ]), "gap.gpx")

    expect(result.courses).to be_empty
    expect(result.rejections.map(&:reason)).to eq([ "multiple_parts" ])
  end

  it "refuses three parts when only two touch" do
    first = [ 6.0, 45.0 ]
    junction = [ 6.001, 45.0 ]
    last = [ 6.002, 45.0 ]
    parts = [ [ first, junction ], [ junction, last ], [ [ 6.1, 45.0 ], [ 6.101, 45.0 ] ] ]

    result = read(gpx_parts(parts), "gap.gpx")

    expect(result.courses).to be_empty
    expect(result.rejections.map(&:reason)).to eq([ "multiple_parts" ])
  end

  it "gives split and unsplit versions of one line the same digest" do
    first = [ 6.0, 45.0 ]
    junction = [ 6.001, 45.0 ]
    last = [ 6.002, 45.0 ]

    split = read(gpx_parts([ [ first, junction ], [ junction, last ] ]), "split.gpx")
    unsplit = read(gpx_parts([ [ first, junction, last ] ]), "unsplit.gpx")

    expect(split.courses.sole.digest).to eq(unsplit.courses.sole.digest)
  end

  it "applies the point limit after joining and removing a duplicate junction" do
    stub_const("#{described_class}::MAX_POINTS", 3)
    first = [ 6.0, 45.0 ]
    junction = [ 6.001, 45.0 ]
    snapped = [ 6.00103, 45.0 ]
    last = [ 6.002, 45.0 ]

    exact = read(gpx_parts([ [ first, junction ], [ junction, last ] ]), "exact.gpx")
    spaced = read(gpx_parts([ [ first, junction ], [ snapped, last ] ]), "spaced.gpx")

    expect(exact.rejections).to be_empty
    expect(exact.courses.sole.coordinates.length).to eq(3)
    expect(spaced.courses).to be_empty
    expect(spaced.rejections.map(&:reason)).to eq([ "too_many_points" ])
  end

  it "reads GeoJSON features with their properties" do
    document = {
      type: "FeatureCollection",
      features: [
        { type: "Feature", properties: { name: "Sprint", kind: "segment", sport: "cycling", key: "sprint" },
          geometry: { type: "LineString", coordinates: [ [ 6.4, 45.0, 10 ], [ 6.41, 45.0, 12 ] ] } },
        { type: "Feature", properties: { name: "Bad", kind: "spiral" },
          geometry: { type: "LineString", coordinates: [ [ 6.4, 45.0 ], [ 6.41, 45.0 ] ] } },
        { type: "Feature", properties: { name: "Again", key: "sprint" },
          geometry: { type: "LineString", coordinates: [ [ 6.4, 45.0 ], [ 6.42, 45.0 ] ] } }
      ]
    }.to_json

    result = read(document, "courses.geojson")

    expect(result.courses.map(&:key)).to eq([ "sprint" ])
    expect(result.courses.first).to have_attributes(kind: "segment", sport_slug: "cycling")
    expect(result.rejections.map(&:reason)).to contain_exactly("invalid_kind", "duplicate_key")
  end

  it "joins a GeoJSON MultiLineString whose parts touch" do
    first = [ 6.0, 45.0 ]
    junction = [ 6.001, 45.0 ]
    last = [ 6.002, 45.0 ]
    document = { type: "MultiLineString", coordinates: [ [ first, junction ], [ junction, last ] ] }.to_json

    result = read(document, "joined.geojson")

    expect(result.rejections).to be_empty
    expect(result.courses.sole.coordinates).to eq([ first, junction, last ])
  end

  it "refuses invalid coordinates, a single point and a zero-length line" do
    document = {
      type: "FeatureCollection",
      features: [
        { type: "Feature", properties: { name: "Off" }, geometry: { type: "LineString", coordinates: [ [ 200, 45 ], [ 6, 45 ] ] } },
        { type: "Feature", properties: { name: "Dot" }, geometry: { type: "LineString", coordinates: [ [ 6, 45 ] ] } },
        { type: "Feature", properties: { name: "Still" }, geometry: { type: "LineString", coordinates: [ [ 6, 45 ], [ 6, 45 ] ] } }
      ]
    }.to_json

    result = read(document, "bad.geojson")

    expect(result.courses).to be_empty
    expect(result.rejections.map(&:reason)).to eq(%w[invalid_coordinates too_few_points zero_length])
  end

  it "raises on an unreadable file, an empty one or too many courses" do
    expect { read("not a file", "x.geojson") }.to raise_error(described_class::InvalidFileError, "malformed")
    expect { read("<gpx", "x.gpx") }.to raise_error(described_class::InvalidFileError, "malformed")
    expect { read({ type: "FeatureCollection", features: [] }.to_json, "x.geojson") }
      .to raise_error(described_class::InvalidFileError, "no_course")
    stub_const("#{described_class}::MAX_COURSES", 1)
    expect { read(gpx, "x.gpx") }.to raise_error(described_class::InvalidFileError, "too_many_courses")
  end

  it "refuses a file larger than the limit" do
    stub_const("#{described_class}::MAX_BYTES", 10)

    expect { read(gpx, "x.gpx") }.to raise_error(described_class::InvalidFileError, "too_large")
  end
end
