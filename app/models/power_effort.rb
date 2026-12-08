# frozen_string_literal: true

# One power-duration effort inside a single workout, rebuilt from the stored
# track points by `PowerEfforts::Rebuild`. Display-only: never URL-addressable
# and never federated. See docs/dev/POWER.md.
class PowerEffort < ApplicationRecord
  belongs_to :user, inverse_of: :power_efforts
  belongs_to :sport, inverse_of: :power_efforts
  belongs_to :workout, inverse_of: :power_efforts

  validates :duration_key, presence: true, uniqueness: { scope: :workout_id }
  validates :duration_seconds, numericality: { only_integer: true, greater_than: 0 }
  validates :average_power, numericality: { only_integer: true, greater_than: 0 }
  validates :started_at, presence: true
  validates :start_offset_meters, :end_offset_meters,
            numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validate :end_offset_follows_start_offset

  private

  def end_offset_follows_start_offset
    return if start_offset_meters.nil? || end_offset_meters.nil?

    errors.add(:end_offset_meters, :greater_than_or_equal_to, count: start_offset_meters) if end_offset_meters < start_offset_meters
  end
end
