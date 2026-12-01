# frozen_string_literal: true

require "rails_helper"

# docs/dev/CATALOGS.md §3, §4: a catalog course is a candidate only for the
# activities of its practice place, and only while its catalog is enabled.
RSpec.describe Segments::CandidateQuery, "catalog courses" do
  let(:virtual_ride) { catalog_sport("cycling_virtual") }
  let(:ride) { create(:sport) }
  let(:real_catalog) { create(:course_catalog) }
  let(:zwift_catalog) { create(:course_catalog, :zwift) }

  def recording(sport:, source: nil, distance: 250.0)
    workout = create(:workout, sport:, source: source || "RSpec", distance:)
    create(:track_segment, workout:)
    workout
  end

  it "offers a real-world catalog's segment to a real activity of any member" do
    course = create(:catalog_course, catalog: real_catalog)
    workout = recording(sport: ride)

    expect(described_class.for_workout(workout)).to include(course)
  end

  it "never offers a virtual catalog's course to a real activity, nor the reverse" do
    zwift_course = create(:catalog_course, catalog: zwift_catalog)
    real_course = create(:catalog_course, catalog: real_catalog)
    real_ride = recording(sport: ride)
    zwift_ride = recording(sport: virtual_ride, source: "Zwift")

    expect(described_class.for_workout(real_ride)).to include(real_course)
    expect(described_class.for_workout(real_ride)).not_to include(zwift_course)
    expect(described_class.for_workout(zwift_ride)).to include(zwift_course)
    expect(described_class.for_workout(zwift_ride)).not_to include(real_course)
  end

  it "offers no catalog course to a virtual activity of an unknown platform" do
    course = create(:catalog_course, catalog: zwift_catalog)
    workout = recording(sport: virtual_ride, source: "Some Game")

    expect(workout.practice_place).to be_nil
    expect(described_class.for_workout(workout)).not_to include(course)
  end

  it "offers nothing from a disabled catalog or an archived course" do
    disabled = create(:catalog_course, catalog: create(:course_catalog, active: false))
    archived = create(:catalog_course, catalog: real_catalog, active: false)
    workout = recording(sport: ride)

    expect(described_class.for_workout(workout)).not_to include(disabled, archived)
  end

  it "offers a catalog route to every member's end-to-end candidate" do
    route = create(:catalog_course, :route, catalog: real_catalog, match_tolerance_meters: 100)
    workout = recording(sport: ride)

    expect(described_class.for_route_workout(workout)).to include(route)
  end

  it "offers a catalog loop to a recording only" do
    loop_course = create(:catalog_course, :loop, catalog: real_catalog)
    workout = recording(sport: ride)

    expect(described_class.for_workout(workout)).to include(loop_course)
  end

  it "backfills the activities of the catalog's practice place only" do
    course = create(:catalog_course, catalog: real_catalog)
    real_ride = recording(sport: ride)
    zwift_ride = recording(sport: virtual_ride, source: "Zwift")

    expect(described_class.for_segment(course)).to include(real_ride)
    expect(described_class.for_segment(course)).not_to include(zwift_ride)
  end
end
