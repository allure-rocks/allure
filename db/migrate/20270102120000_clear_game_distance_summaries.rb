# frozen_string_literal: true

# A stored assistant summary may name figures hidden by the game-distance mark
# (docs/dev/VIRTUAL-PLATFORMS.md §7.3). Delete those derived texts in one
# statement; afterwards the owner can request a new summary from the activity
# page, and the operator's summaries sweep writes the recent ones
# (docs/dev/AI.md §6).
class ClearGameDistanceSummaries < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM workout_summaries WHERE workout_id IN (SELECT id FROM workouts WHERE game_distance)"
  end

  def down
    # Derived data has no inverse: owners can request new summaries from activity
    # pages, and the operator's summaries sweep writes recent rows again
    # (docs/dev/AI.md §6).
  end
end
