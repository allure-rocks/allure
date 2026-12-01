# frozen_string_literal: true

require "rails_helper"

# docs/dev/CATALOGS.md §4: catalog courses are matched for every member, and
# the detected-loop reconciliation never releases a catalog loop's efforts.
RSpec.describe Segments::MatchWorkoutJob, "catalog courses" do
  let(:catalog) { create(:course_catalog) }

  it "records a member's effort on an enabled catalog segment" do
    workout = create(:workout)
    create(:track_segment, workout:)
    course = create(:catalog_course, catalog:)

    described_class.perform_now(workout)

    expect(SegmentEffort.find_by(segment: course, workout:)).to have_attributes(user: workout.user)
    expect(course.reload.athletes_count).to eq(1)
  end

  it "keeps a catalog loop's efforts when no detected loop claims them" do
    workout = create(:workout)
    create(:track_segment, workout:)
    factory = RGeo::Geographic.spherical_factory(srid: 4326)
    far = factory.point(1.0, 1.0)
    loop_course = create(:catalog_course, :loop, catalog:, start_point: far, end_point: far)
    effort = create(:segment_effort, workout:, segment: loop_course, user: workout.user, sport: workout.sport)

    described_class.perform_now(workout)

    expect(SegmentEffort.exists?(effort.id)).to be(true)
  end

  it "matches nothing from a disabled catalog" do
    workout = create(:workout)
    create(:track_segment, workout:)
    course = create(:catalog_course, catalog: create(:course_catalog, active: false))

    described_class.perform_now(workout)

    expect(SegmentEffort.where(segment: course)).to be_empty
  end
end
