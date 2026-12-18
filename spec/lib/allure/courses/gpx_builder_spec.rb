# frozen_string_literal: true

require "rails_helper"

RSpec.describe Allure::Courses::GpxBuilder do
  let(:segment) do
    build(:segment, :route, name: "Col & co", description: "A <planned> line",
          elevation_profile: [ { "d" => 0.0, "ele" => 100.0 }, { "d" => 100.0, "ele" => 200.0 } ])
  end

  it "writes one planned track with coordinates, escaped text and no timestamps" do
    builder = described_class.new(segment:)
    allow(builder).to receive(:coordinates).and_return([ [ 6.4, 45.0 ], [ 6.5, 45.1 ], [ 6.6, 45.2 ] ])
    allow(builder).to receive(:distances).and_return([ 0.0, 50.0, 100.0 ])

    document = Nokogiri::XML(builder.call)
    namespace = { "gpx" => "http://www.topografix.com/GPX/1/1" }

    expect(document.xpath("//gpx:time", namespace)).to be_empty
    expect(document.at_xpath("//gpx:trk/gpx:name", namespace).text).to eq("Col & co")
    expect(document.at_xpath("//gpx:trk/gpx:desc", namespace).text).to eq("A <planned> line")
    expect(document.xpath("//gpx:trkpt", namespace).map { |point| [ point["lon"], point["lat"] ] }).to eq(
      [ [ "6.4000000", "45.0000000" ], [ "6.5000000", "45.1000000" ], [ "6.6000000", "45.2000000" ] ]
    )
    expect(document.xpath("//gpx:ele", namespace).map(&:text)).to eq([ "100.00", "150.00", "200.00" ])
  end

  it "omits elevation when the course has no stored profile" do
    segment.elevation_profile = []

    document = Nokogiri::XML(described_class.new(segment:).call)

    expect(document.xpath("//gpx:ele", "gpx" => "http://www.topografix.com/GPX/1/1")).to be_empty
  end
end
