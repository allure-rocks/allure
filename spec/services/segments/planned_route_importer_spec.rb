# frozen_string_literal: true

require "rails_helper"

RSpec.describe Segments::PlannedRouteImporter do
  let(:user) { create(:user) }
  let(:sport) { catalog_sport("cycling") }

  before { sport }

  def course(name: "Col du Test", coordinates: [ [ 6.4074, 45.0710 ], [ 6.4092, 45.0728 ] ], sport_slug: "cycling")
    Allure::Courses::Course.new(
      key: "col-du-test", name:, coordinates:, elevations: [ 100, 112 ], sport_slug:
    )
  end

  it "creates a private route without a source workout and derives its measurements" do
    result = described_class.new(user:, course:, import_key: "wanderer-trail-1").call

    expect(result).to be_success
    expect(result).to be_created
    route = result.segment
    expect(route).to have_attributes(
      user: user, kind: "route", visibility: "private", source_workout: nil,
      import_key: "wanderer-trail-1", name: "Col du Test", sport: sport,
      match_tolerance_meters: Segments::Creator::ROUTE_MATCH_TOLERANCE_METERS
    )
    expect(route.import_digest).to eq(course.digest)
    expect(route.distance).to be_within(1).of(245)
    expect(route.ascent).to eq(12)
    expect(route.elevation_profile).to be_present
  end

  it "returns the existing route when the same key and geometry are replayed" do
    first = described_class.new(user:, course:, import_key: "trail-1").call.segment

    result = described_class.new(user:, course: course(name: "A new name"), import_key: "trail-1").call

    expect(result.status).to eq(:unchanged)
    expect(result.segment).to eq(first)
    expect(first.reload.name).to eq("Col du Test")
    expect(user.segments.count).to eq(1)
  end

  it "deduplicates the same geometry even when the caller used another key" do
    first = described_class.new(user:, course:, import_key: "trail-1").call.segment

    result = described_class.new(user:, course:, import_key: "trail-2").call

    expect(result.status).to eq(:unchanged)
    expect(result.segment).to eq(first)
    expect(user.segments.count).to eq(1)
  end

  it "uses the geometry digest as the key when no key is supplied" do
    result = described_class.new(user:, course:).call

    expect(result.segment.import_key).to eq(course.digest)
    expect(described_class.new(user:, course:).call.status).to eq(:unchanged)
    expect(user.segments.count).to eq(1)
  end

  it "refuses to reuse a key for a different geometry" do
    described_class.new(user:, course:, import_key: "trail-1").call

    expect do
      described_class.new(
        user:, course: course(coordinates: [ [ 6.4074, 45.0710 ], [ 6.4100, 45.0730 ] ]), import_key: "trail-1"
      ).call
    end.to raise_error(described_class::ImportConflict)
    expect(user.segments.count).to eq(1)
  end

  it "keeps import keys scoped to their owner" do
    other = create(:user)
    described_class.new(user:, course:, import_key: "shared-key").call

    result = described_class.new(user: other, course:, import_key: "shared-key").call

    expect(result).to be_created
    expect(other.segments.sole.import_key).to eq("shared-key")
  end

  it "backfills an existing recording through the ordinary route matcher" do
    workout = create(:workout, user:, sport:)
    create(:track_segment, workout:)
    route = described_class.new(user:, course:, import_key: "trail-1").call.segment

    expect do
      Segments::BackfillSegmentJob.perform_now(route)
    end.to have_enqueued_job(Segments::MatchWorkoutJob).with(workout)

    Segments::MatchWorkoutJob.perform_now(workout)

    expect(SegmentEffort.find_by!(segment: route, workout:)).to have_attributes(user:, sport:, occurrence_index: 0)
    expect(route.reload).to have_attributes(efforts_count: 1, athletes_count: 1)
  end

  it "returns an invalid route without persisting it when the course is invalid" do
    result = described_class.new(user:, course: course(name: ""), import_key: "trail-1").call

    expect(result).not_to be_success
    expect(result.status).to eq(:invalid)
    expect(result.segment.errors).to be_present
    expect(user.segments.count).to eq(0)
  end
end
