class AddRecordsExcludedToWorkouts < ActiveRecord::Migration[8.1]
  def change
    add_column :workouts, :records_excluded, :boolean, default: false, null: false
  end
end
