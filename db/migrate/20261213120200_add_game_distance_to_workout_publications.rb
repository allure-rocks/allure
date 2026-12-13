# frozen_string_literal: true

# docs/dev/VIRTUAL-PLATFORMS.md §7.3: the frozen snapshot keeps the owner's
# game-distance mark as a local flag, so the publication's own page can name
# what the distance is. It never enters the representation, so a federated
# payload stays byte-identical to what receivers already parse.
class AddGameDistanceToWorkoutPublications < ActiveRecord::Migration[8.1]
  def change
    add_column :workout_publications, :game_distance, :boolean, default: false, null: false
  end
end
