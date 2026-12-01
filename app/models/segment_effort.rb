# frozen_string_literal: true

class SegmentEffort < ApplicationRecord
  include HasShortId

  belongs_to :segment, inverse_of: :segment_efforts
  belongs_to :workout, inverse_of: :segment_efforts
  belongs_to :user, inverse_of: :segment_efforts
  belongs_to :sport, inverse_of: :segment_efforts
  has_many :detected_laps, dependent: :nullify, inverse_of: :segment_effort

  # The efforts a workout lists: every member course's, and a catalog course's
  # only while its catalog is enabled and the course is live
  # (docs/dev/CATALOGS.md §4).
  scope :on_listed_courses, -> { where(segment_id: Segment.member_owned.or(Segment.live_catalog_courses).select(:id)) }

  # A route is matched inside a recording, so a route effort does not mean the
  # recording *is* that route: a long outing can contain a short route it is
  # not. Only an effort covering at least ROUTE_COVERAGE_RATIO of the recording
  # counts as the recording itself — the recurring-route detector and the
  # suggestion banner use it (docs/dev/SEGMENTS.md §4.7).
  ROUTE_COVERAGE_RATIO = 0.9
  scope :route_covering_recording, lambda {
    joins(:segment, :workout)
      .where(segments: { kind: "route" })
      .where("segment_efforts.distance >= workouts.distance * ?", ROUTE_COVERAGE_RATIO)
      .select("segment_efforts.workout_id")
  }

  validates :uuid, uniqueness: true, allow_nil: true
  validates :occurrence_index,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 },
            uniqueness: { scope: [ :segment_id, :workout_id ] }
  validates :started_at, presence: true
  validates :elapsed_time, numericality: { only_integer: true, greater_than: 0 }
  validates :moving_time, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :distance, :average_speed, :start_offset_meters, :deviation_meters,
            numericality: { greater_than_or_equal_to: 0 }
  validates :ascent, :descent, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :average_pace, :average_heart_rate, :max_heart_rate,
            :average_cadence, :average_power, :max_power, :grade_adjusted_pace,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :start_point_index, :end_point_index, :matcher_version,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :personal_best, :anonymous, inclusion: { in: [ true, false ] }
  validate :moving_time_does_not_exceed_elapsed_time
  validate :end_point_follows_start_point

  private

  def moving_time_does_not_exceed_elapsed_time
    return unless moving_time && elapsed_time

    errors.add(:moving_time, :less_than_or_equal_to, count: elapsed_time) if moving_time > elapsed_time
  end

  def end_point_follows_start_point
    return unless start_point_index && end_point_index

    errors.add(:end_point_index, :greater_than, count: start_point_index) if end_point_index <= start_point_index
  end
end
