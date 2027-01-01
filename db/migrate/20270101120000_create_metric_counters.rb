# frozen_string_literal: true

# Durable totals for metrics written by workers. The web process exports the
# differences from these rows because its Prometheus counters cannot be set.
class CreateMetricCounters < ActiveRecord::Migration[8.1]
  def change
    create_table :metric_counters do |t|
      t.string :name, null: false
      t.jsonb :labels, null: false, default: {}
      t.float :value, null: false, default: 0
      t.timestamps

      t.index %i[name labels], unique: true
      t.check_constraint "value >= 0", name: "metric_counters_value_nonnegative"
    end
  end
end
