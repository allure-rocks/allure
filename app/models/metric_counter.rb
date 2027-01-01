# frozen_string_literal: true

# A cumulative, worker-written metric total. The unique index on name and labels
# makes the upsert in +add+ atomic across concurrent workers.
class MetricCounter < ApplicationRecord
  before_validation :normalize_labels

  validates :name, presence: true
  validates :value, numericality: { greater_than_or_equal_to: 0 }

  def self.add(name:, labels: {}, by: 1)
    amount = Float(by)
    raise ArgumentError, "metric increments must be finite and non-negative" unless amount.finite? && amount >= 0

    now = Time.current
    binds = { name: name.to_s, labels: normalized_labels(labels).to_json, value: amount, now: now }
    sql = sanitize_sql_array([ <<~SQL, binds ])
      INSERT INTO metric_counters (name, labels, value, created_at, updated_at)
      VALUES (:name, :labels, :value, :now, :now)
      ON CONFLICT (name, labels) DO UPDATE SET
        value = metric_counters.value + EXCLUDED.value,
        updated_at = EXCLUDED.updated_at
    SQL
    connection.execute(sql)
  end

  def self.normalized_labels(labels)
    labels.to_h { |key, value| [ key.to_s, value.to_s ] }.sort.to_h
  end

  private

  def normalize_labels
    self.labels = self.class.normalized_labels(labels)
  end
end
