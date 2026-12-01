# frozen_string_literal: true

require "rails_helper"

# docs/dev/CATALOGS.md §7: a bundled catalog is created disabled, its data is
# applied only when its version changes, and the operator's switch stands.
RSpec.describe Catalogs::BundledInstaller do
  def definition(version:, courses:)
    Allure::Catalogs::Bundled::Definition.new(
      key: "zwift", name: "Zwift", description: nil, platform: "zwift", attribution: "© Zwift · zwift-data",
      license: "MIT", source_url: "https://github.com/andipaetzold/zwift-data", data_version: version, courses:
    )
  end

  def course(key, longitude = 166.95)
    Allure::Catalogs::Course.new(key:, name: key.titleize, kind: "segment",
                                 coordinates: [ [ longitude, -11.68 ], [ longitude + 0.002, -11.68 ] ])
  end

  it "creates the catalog disabled with its courses" do
    catalog = described_class.new(definitions: [ definition(version: "1", courses: [ course("sprint") ]) ]).call.sole

    expect(catalog).to have_attributes(source: "bundled", platform: "zwift", active: false, data_version: "1")
    expect(catalog.segments.pluck(:catalog_key)).to eq([ "sprint" ])
  end

  it "leaves the courses alone while the version is unchanged and keeps the operator's switch" do
    described_class.new(definitions: [ definition(version: "1", courses: [ course("sprint") ]) ]).call
    CourseCatalog.find_by!(key: "zwift").update!(active: true)

    described_class.new(definitions: [ definition(version: "1", courses: [ course("other") ]) ]).call

    catalog = CourseCatalog.find_by!(key: "zwift")
    expect(catalog.active).to be(true)
    expect(catalog.segments.pluck(:catalog_key)).to eq([ "sprint" ])
  end

  it "applies a new release and archives the courses it dropped" do
    allow(Catalogs::BackfillJob).to receive(:perform_later)
    described_class.new(definitions: [ definition(version: "1", courses: [ course("sprint"), course("kom", 166.96) ]) ]).call

    described_class.new(definitions: [ definition(version: "2", courses: [ course("sprint") ]) ]).call

    catalog = CourseCatalog.find_by!(key: "zwift")
    expect(catalog.data_version).to eq("2")
    expect(catalog.segments.where(active: true).pluck(:catalog_key)).to eq([ "sprint" ])
  end
end
