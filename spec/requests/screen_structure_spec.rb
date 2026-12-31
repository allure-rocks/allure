# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Member screen structure", type: :request do
  let(:user) { create(:user) }

  before { sign_in_as(user) }

  it "walks the main member pages without skipping a heading level" do
    batch = create(:workout_import_batch, user:)
    segment = create(:segment, user:)
    create(:equipment, user:)
    create(:workout, user:)
    paths = [
      me_path,
      stats_path,
      by_time_stats_path,
      by_sport_stats_path,
      people_path,
      equipments_path,
      workout_import_path(batch),
      segment_path(segment),
      workouts_path,
      profile_path(user.username)
    ]

    failures = paths.filter_map do |path|
      get path
      expect(response).to have_http_status(:ok), path
      levels = response.parsed_body.css("#main-content h1, #main-content h2, #main-content h3, #main-content h4, #main-content h5, #main-content h6").map { |heading| heading.name.delete_prefix("h").to_i }
      skipped = levels.each_cons(2).select { |previous, next_level| next_level > previous + 1 }
      "#{path}: heading levels #{levels.inspect}" if skipped.any?
    end

    expect(failures).to be_empty, failures.join("\n")
  end
end
