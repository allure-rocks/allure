# frozen_string_literal: true

require "rails_helper"

# docs/dev/CATALOGS.md §5: one match job per candidate activity for a whole
# catalog, kept to its practice place.
RSpec.describe Catalogs::BackfillJob do
  it "enqueues one match job per activity, however many courses it crosses" do
    catalog = create(:course_catalog)
    create(:catalog_course, catalog:)
    create(:catalog_course, catalog:)
    workout = create(:workout)
    create(:track_segment, workout:)
    zwift_ride = create(:workout, sport: catalog_sport("cycling_virtual"), source: "Zwift")
    create(:track_segment, workout: zwift_ride)
    allow(Segments::MatchWorkoutJob).to receive(:perform_later)

    described_class.perform_now(catalog)

    expect(Segments::MatchWorkoutJob).to have_received(:perform_later).with(workout).once
    expect(Segments::MatchWorkoutJob).not_to have_received(:perform_later).with(zwift_ride)
  end

  it "keeps a virtual catalog to the recordings of its platform" do
    catalog = create(:course_catalog, :zwift)
    create(:catalog_course, catalog:)
    virtual = catalog_sport("cycling_virtual")
    zwift_ride = create(:workout, sport: virtual, source: "Zwift")
    other_game = create(:workout, sport: virtual, source: "Other Game")
    [ zwift_ride, other_game ].each { |workout| create(:track_segment, workout:) }
    allow(Segments::MatchWorkoutJob).to receive(:perform_later)

    described_class.perform_now(catalog)

    expect(Segments::MatchWorkoutJob).to have_received(:perform_later).with(zwift_ride).once
    expect(Segments::MatchWorkoutJob).not_to have_received(:perform_later).with(other_game)
  end

  it "does nothing for a disabled catalog" do
    catalog = create(:course_catalog, active: false)
    create(:catalog_course, catalog:)
    workout = create(:workout)
    create(:track_segment, workout:)
    allow(Segments::MatchWorkoutJob).to receive(:perform_later)

    described_class.perform_now(catalog)

    expect(Segments::MatchWorkoutJob).not_to have_received(:perform_later)
  end
end
