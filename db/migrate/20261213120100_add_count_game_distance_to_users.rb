# frozen_string_literal: true

# docs/dev/VIRTUAL-PLATFORMS.md §7.3: whether the account counts a game's own
# distance and elevation in its totals. Off by default, because the figure
# describes the game's model, not the effort.
class AddCountGameDistanceToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :count_game_distance, :boolean, default: false, null: false
  end
end
