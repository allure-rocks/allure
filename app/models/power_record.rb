# frozen_string_literal: true

# One best power over a standard duration for a (user, sport), recomputed by
# `Records::RecomputeService` from the user's `power_efforts`. Mirrors
# `EffortRecord`: the source workout may be deleted (`workout_id` is nullified
# and a recompute re-points the row to the runner-up). See docs/dev/POWER.md.
class PowerRecord < ApplicationRecord
  belongs_to :user, inverse_of: :power_records
  belongs_to :sport, inverse_of: :power_records
  belongs_to :workout, optional: true, inverse_of: :power_records

  validates :duration_key, presence: true, uniqueness: { scope: %i[user_id sport_id] }
  validates :duration_seconds, numericality: { only_integer: true, greater_than: 0 }
  validates :average_power, numericality: { only_integer: true, greater_than: 0 }
  validates :workout_started_at, presence: true
end
