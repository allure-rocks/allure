# frozen_string_literal: true

# docs/dev/POWER.md: the power-duration curve of a recording and the power
# records derived from it, mirroring `best_efforts` and `effort_records`.
class CreatePowerEffortsAndPowerRecords < ActiveRecord::Migration[8.1]
  def change
    create_table :power_efforts do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :sport, null: false, foreign_key: true
      t.references :workout, null: false, foreign_key: { on_delete: :cascade }
      t.string :duration_key, null: false
      t.integer :duration_seconds, null: false
      t.integer :average_power, null: false
      t.datetime :started_at, null: false
      t.decimal :start_offset_meters, precision: 14, scale: 3
      t.decimal :end_offset_meters, precision: 14, scale: 3
      t.timestamps
    end
    add_index :power_efforts, %i[workout_id duration_key], unique: true
    add_index :power_efforts, %i[user_id sport_id duration_key average_power],
              name: "index_power_efforts_on_user_sport_duration_power"
    add_check_constraint :power_efforts, "duration_seconds > 0 AND average_power > 0",
                         name: "power_efforts_positive_metrics"
    add_check_constraint :power_efforts,
                         "(start_offset_meters IS NULL OR start_offset_meters >= 0) AND " \
                         "(end_offset_meters IS NULL OR end_offset_meters >= 0)",
                         name: "power_efforts_offsets"
    add_check_constraint :power_efforts,
                         "start_offset_meters IS NULL OR end_offset_meters IS NULL OR " \
                         "end_offset_meters >= start_offset_meters",
                         name: "power_efforts_end_offset"

    create_table :power_records do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :sport, null: false, foreign_key: true
      t.references :workout, null: true, foreign_key: { on_delete: :nullify }
      t.string :duration_key, null: false
      t.integer :duration_seconds, null: false
      t.integer :average_power, null: false
      t.datetime :workout_started_at, null: false
      t.timestamps
    end
    add_index :power_records, %i[user_id sport_id duration_key], unique: true,
              name: "index_power_records_on_user_sport_duration"
    add_check_constraint :power_records, "duration_seconds > 0 AND average_power > 0",
                         name: "power_records_positive_metrics"

    add_column :workouts, :power_efforts_version, :integer, null: false, default: 0
  end
end
