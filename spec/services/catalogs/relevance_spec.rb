# frozen_string_literal: true

require "rails_helper"

# The Catalogues tab's groups (docs/dev/CATALOGS.md §9): every active catalog,
# ordered relevant → others. A catalog is relevant when the viewer holds an
# effort on one of its courses, its practice place is one of the anchor
# workouts' practice places, or one of its courses lies within the nearby
# radius of a real anchor.
RSpec.describe Catalogs::Relevance do
  let(:viewer) { create(:user) }
  let(:sport) { create(:sport) }
  let(:virtual_sport) { catalog_sport("cycling_virtual") }
  let(:home) { RGeo::Geographic.spherical_factory(srid: 4326).point(6.4074, 45.0710) }
  let(:factory) { RGeo::Geographic.spherical_factory(srid: 4326) }

  def groups
    described_class.new(viewer:).groups.to_h { |group| [ group.key, group.catalogs.map(&:catalog).map(&:key) ] }
  end

  it "puts a catalog the viewer holds an effort on in the relevant group" do
    effort_catalog = create(:course_catalog, name: "Cols du club")
    course = create(:catalog_course, catalog: effort_catalog, sport:)
    workout = create(:workout, user: viewer, sport:, start_point: home)
    create(:segment_effort, segment: course, workout:, user: viewer, sport:, elapsed_time: 100, moving_time: 95)
    other = create(:course_catalog, name: "Sans rapport")

    expect(groups[:relevant]).to eq([ effort_catalog.key ])
    expect(groups[:others]).to eq([ other.key ])
  end

  it "names a catalog of the viewer's practice places relevant" do
    zwift = create(:course_catalog, :zwift)
    create(:catalog_course, catalog: zwift, sport: virtual_sport)
    create(:workout, user: viewer, sport: virtual_sport, source: "Zwift", start_point: home)
    other = create(:course_catalog, name: "Sans rapport")

    expect(groups[:relevant]).to eq([ zwift.key ])
    expect(groups[:others]).to eq([ other.key ])
  end

  it "names a real catalog within the nearby radius relevant" do
    catalog = create(:course_catalog, name: "Cols du club")
    create(:catalog_course, catalog:, sport:)
    create(:workout, user: viewer, sport:, start_point: home)

    expect(groups[:relevant]).to eq([ catalog.key ])
  end

  it "sends an unrelated real catalog to the others group" do
    catalog = create(:course_catalog, name: "Cols du club")
    far = factory.point(2.35, 48.85)
    create(:catalog_course, catalog:, sport:,
                            geom: factory.line_string([ far, factory.point(2.3515, 48.856) ]),
                            start_point: far,
                            end_point: factory.point(2.3515, 48.856),
                            bounds: [ 48.85, 2.35, 48.856, 2.3515 ])
    create(:workout, user: viewer, sport:, start_point: home)

    expect(groups[:others]).to eq([ catalog.key ])
  end

  it "counts a catalog's segments, routes and loops apart" do
    catalog = create(:course_catalog, name: "Cols du club")
    create(:catalog_course, catalog:, sport:)
    create(:catalog_course, :route, catalog:, sport:)
    create(:catalog_course, :route, catalog:, sport:)
    create(:catalog_course, :loop, catalog:, sport:)

    card = described_class.new(viewer:).groups.flat_map(&:catalogs).first

    expect(card.segments_count).to eq(1)
    expect(card.routes_count).to eq(2)
    expect(card.loops_count).to eq(1)
  end

  it "leaves a disabled catalog out of every group" do
    disabled = create(:course_catalog, name: "Cols du club", active: false)
    create(:catalog_course, catalog: disabled, sport:)

    expect(groups[:relevant]).to be_empty
    expect(groups[:others]).to be_empty
  end
end
