# frozen_string_literal: true

require "rails_helper"

# docs/dev/CATALOGS.md §5: applying is idempotent and keyed on the course key.
RSpec.describe Catalogs::Apply do
  let(:catalog) { create(:course_catalog) }

  def course(key: "col", name: "Col", coordinates: [ [ 6.4074, 45.0710 ], [ 6.4092, 45.0728 ] ], **attributes)
    Allure::Catalogs::Course.new(key:, name:, coordinates:, elevations: [ 100, 112 ], **attributes)
  end

  it "creates a public catalog course with its measured figures" do
    result = described_class.new(catalog:, courses: [ course ]).call

    created = catalog.segments.sole
    expect(result.created).to eq(1)
    expect(created).to have_attributes(catalog_key: "col", name: "Col", visibility: "public", user_id: nil,
                                       kind: "segment", match_tolerance_meters: 25)
    expect(created.distance).to be_within(1).of(245)
    expect(created.ascent).to eq(12)
    expect(created.elevation_profile).to be_present
  end

  it "writes nothing when the same data is applied again" do
    described_class.new(catalog:, courses: [ course ]).call

    result = described_class.new(catalog:, courses: [ course ]).call

    expect(result).to have_attributes(created: 0, updated: 0, replaced: 0, unchanged: 1, segment_ids: [])
    expect(catalog.segments.count).to eq(1)
  end

  it "renames in place and keeps the efforts" do
    described_class.new(catalog:, courses: [ course ]).call
    live = catalog.segments.sole
    effort = create(:segment_effort, segment: live)

    result = described_class.new(catalog:, courses: [ course(name: "Col renamed") ]).call

    expect(result.updated).to eq(1)
    expect(result.segment_ids).to be_empty
    expect(live.reload.name).to eq("Col renamed")
    expect(SegmentEffort.exists?(effort.id)).to be(true)
  end

  it "matches the course again when its kind changes" do
    described_class.new(catalog:, courses: [ course ]).call
    live = catalog.segments.sole
    create(:segment_effort, segment: live)

    result = described_class.new(catalog:, courses: [ course(kind: "route") ]).call

    expect(result.segment_ids).to eq([ live.id ])
    expect(live.reload.kind).to eq("route")
    expect(live.segment_efforts).to be_empty
  end

  it "archives a course whose geometry changed, keeping its efforts and copying the opt-outs" do
    described_class.new(catalog:, courses: [ course ]).call
    previous = catalog.segments.sole
    effort = create(:segment_effort, segment: previous)
    opted_out = create(:user)
    SegmentOptOut.create!(segment: previous, user: opted_out)

    result = described_class.new(catalog:, courses: [ course(coordinates: [ [ 6.4074, 45.0710 ], [ 6.4100, 45.0730 ] ]) ]).call

    replacement = catalog.segments.find_by!(active: true)
    expect(result.replaced).to eq(1)
    expect(previous.reload.active).to be(false)
    expect(SegmentEffort.find(effort.id).segment).to eq(previous)
    expect(replacement.catalog_key).to eq("col")
    expect(replacement.segment_opt_outs.pluck(:user_id)).to eq([ opted_out.id ])
  end

  it "archives the keys a bundled release no longer carries, and only then" do
    described_class.new(catalog:, courses: [ course, course(key: "other", name: "Other") ]).call

    described_class.new(catalog:, courses: [ course ]).call
    expect(catalog.segments.where(active: true).count).to eq(2)

    result = described_class.new(catalog:, courses: [ course ], archive_missing: true).call
    expect(result.archived).to eq(1)
    expect(catalog.segments.where(active: true).pluck(:catalog_key)).to eq([ "col" ])
  end

  it "backfills the changed courses once, only for an enabled catalog" do
    allow(Catalogs::BackfillJob).to receive(:perform_later)

    described_class.new(catalog: create(:course_catalog, active: false), courses: [ course ]).call
    expect(Catalogs::BackfillJob).not_to have_received(:perform_later)

    described_class.new(catalog:, courses: [ course ]).call
    expect(Catalogs::BackfillJob).to have_received(:perform_later).with(catalog, segment_ids: [ catalog.segments.sole.id ])
  end

  it "previews without writing" do
    described_class.new(catalog:, courses: [ course ]).call

    plans = described_class.new(catalog:, courses: [ course, course(key: "new", name: "New") ]).preview

    expect(plans.map(&:status)).to eq(%w[unchanged new])
    expect(catalog.segments.count).to eq(1)
  end
end
