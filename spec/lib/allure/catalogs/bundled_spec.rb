# frozen_string_literal: true

require "rails_helper"

# docs/dev/CATALOGS.md §7: the committed bundled catalogs are well formed.
RSpec.describe Allure::Catalogs::Bundled do
  let(:zwift) { described_class.all.find { |definition| definition.key == "zwift" } }
  let(:my_whoosh) { described_class.all.find { |definition| definition.key == "my_whoosh" } }

  it "ships the Zwift catalog with unique keys and a known platform" do
    expect(zwift).to have_attributes(platform: "zwift", license: "MIT")
    expect(zwift.courses.map(&:key).uniq.size).to eq(zwift.courses.size)
    expect(zwift.courses.map(&:kind).uniq).to contain_exactly("segment", "route")
  end

  it "stores every line in [longitude, latitude] order inside a Zwift world" do
    platform = Allure::Virtual::Platforms.fetch("zwift")

    zwift.courses.each do |course|
      expect(course.coordinates.length).to be >= 2
      longitude, latitude = course.coordinates.first
      expect(platform.venue_at(longitude:, latitude:)).to be_present, "#{course.key} starts outside every world"
    end
  end

  it "names only virtual sports" do
    slugs = zwift.courses.filter_map(&:sport_slug).uniq

    expect(slugs - %w[cycling_virtual running_virtual]).to be_empty
  end

  it "ships the MyWhoosh catalog with unique keys, known kinds and a known platform" do
    expect(my_whoosh).to have_attributes(
      platform: "my_whoosh", data_version: "0.2.0", license: "Proprietary, redistributed by permission",
      attribution: "© MyWhoosh", source_url: nil
    )
    expect(my_whoosh.courses.map(&:key).uniq.size).to eq(my_whoosh.courses.size)
    expect(my_whoosh.courses.map(&:kind).uniq - %w[segment route]).to be_empty
  end

  it "stores every MyWhoosh line with at least two points in valid longitude/latitude ranges" do
    my_whoosh.courses.each do |course|
      expect(course.coordinates.length).to be >= 2, course.key
      invalid = course.coordinates.reject do |longitude, latitude|
        longitude.between?(-180, 180) && latitude.between?(-90, 90)
      end
      expect(invalid).to be_empty, course.key
    end
  end

  it "names only virtual sports in the MyWhoosh catalog" do
    slugs = my_whoosh.courses.filter_map(&:sport_slug).uniq

    expect(slugs - %w[cycling_virtual running_virtual]).to be_empty
  end
end
