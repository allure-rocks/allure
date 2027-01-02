# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20270102120000_clear_game_distance_summaries").to_s

RSpec.describe ClearGameDistanceSummaries do
  def migrate
    migration = described_class.new
    migration.suppress_messages { migration.migrate(:up) }
  end

  it "deletes only the summaries of workouts marked as game distance" do
    marked = create(:workout, :game_distance)
    unmarked = create(:workout)
    marked_summary = create(:workout_summary, :ready, workout: marked)
    unmarked_summary = create(:workout_summary, :ready, workout: unmarked)

    expect { migrate }.to change(WorkoutSummary, :count).by(-1)

    expect { marked_summary.reload }.to raise_error(ActiveRecord::RecordNotFound)
    expect(unmarked_summary.reload).to be_ready
  end
end
