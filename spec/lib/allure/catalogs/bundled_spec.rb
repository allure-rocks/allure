# frozen_string_literal: true

require "rails_helper"

# docs/dev/CATALOGS.md §7: the committed Zwift catalog is well formed.
RSpec.describe Allure::Catalogs::Bundled do
  let(:zwift) { described_class.all.find { |definition| definition.key == "zwift" } }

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
end
