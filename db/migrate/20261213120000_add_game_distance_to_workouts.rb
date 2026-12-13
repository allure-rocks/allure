# frozen_string_literal: true

# docs/dev/VIRTUAL-PLATFORMS.md §7.3: the owner's statement that a virtual
# workout's distance and elevation are the game's own output, computed with a
# model of another machine, rather than the athlete's effort. The rule is a
# model validation (the sport lives in another table), never a database check.
class AddGameDistanceToWorkouts < ActiveRecord::Migration[8.1]
  def change
    add_column :workouts, :game_distance, :boolean, default: false, null: false
    add_index :workouts, :game_distance, where: "game_distance"
  end
end
