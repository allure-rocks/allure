# frozen_string_literal: true

module Allure
  module Stats
    # Conservative, read-only data checks for the year review. The input values
    # are plain data, not Active Record objects. A finding never changes or
    # excludes an activity. Thresholds are deliberately high: a false alarm is
    # worse than a miss (docs/dev/YEAR-REVIEW.md).
    module SuspiciousActivities
      Activity = Data.define(
        :id, :sport_slug, :virtual, :recording, :started_at, :duration,
        :distance, :average_speed, :contested_metrics
      )
      Finding = Data.define(:id, :reasons)
      Limit = Data.define(:distance_meters, :average_speed_km_h)

      REASONS = %i[contested_metrics probable_duplicate implausible_distance implausible_average_speed].freeze

      DUPLICATE_MIN_OVERLAP_SECONDS = 1_800
      DUPLICATE_MIN_OVERLAP_RATIO = 0.8
      DUPLICATE_MAX_DISTANCE_DIFFERENCE_METERS = 1_000.0
      DUPLICATE_MAX_DISTANCE_DIFFERENCE_RATIO = 0.02

      # Average speed is stored in m/s and converted to km/h for these limits.
      # Sports without a row, and every virtual sport, are not checked: their
      # figures may follow a different model and a false alarm is costly.
      FAMILY_LIMITS = {
        cycling: Limit.new(distance_meters: 5_000_000.0, average_speed_km_h: 120.0),
        running: Limit.new(distance_meters: 2_000_000.0, average_speed_km_h: 36.0),
        walking: Limit.new(distance_meters: 500_000.0, average_speed_km_h: 20.0),
        inline_skating: Limit.new(distance_meters: 1_000_000.0, average_speed_km_h: 70.0),
        swimming: Limit.new(distance_meters: 200_000.0, average_speed_km_h: 15.0),
        paddling: Limit.new(distance_meters: 1_000_000.0, average_speed_km_h: 30.0),
        standup_paddleboarding: Limit.new(distance_meters: 1_000_000.0, average_speed_km_h: 25.0),
        swimrun: Limit.new(distance_meters: 2_000_000.0, average_speed_km_h: 36.0),
        racket: Limit.new(distance_meters: nil, average_speed_km_h: 36.0)
      }.freeze

      module_function

      def call(activities, current_ids:)
        activities = Array(activities)
        current = current_ids.to_h { |id| [ id, true ] }
        reasons = Hash.new { |hash, id| hash[id] = [] }

        activities.each do |activity|
          reasons[activity.id] << :contested_metrics if activity.contested_metrics.any?
          add_implausible_reasons(reasons, activity)
        end
        add_duplicate_reasons(reasons, activities.select(&:recording))

        activities.filter_map do |activity|
          next unless current[activity.id]

          found = REASONS.select { |reason| reasons[activity.id].include?(reason) }
          Finding.new(id: activity.id, reasons: found.freeze).freeze if found.any?
        end.freeze
      end

      def add_implausible_reasons(reasons, activity)
        limit = limit_for(activity)
        return unless limit

        if limit.distance_meters && activity.distance > limit.distance_meters
          reasons[activity.id] << :implausible_distance
        end
        if limit.average_speed_km_h && activity.average_speed * 3.6 > limit.average_speed_km_h
          reasons[activity.id] << :implausible_average_speed
        end
      end
      private_class_method :add_implausible_reasons

      def add_duplicate_reasons(reasons, recordings)
        recordings.group_by { |activity| Allure::Together::SportFamilies.family(activity.sport_slug) }.each_value do |family|
          ordered = family.sort_by { |activity| [ activity.started_at, activity.id ] }
          ordered.each_with_index do |first, index|
            finish = first.started_at + first.duration
            (index + 1...ordered.length).each do |other_index|
              second = ordered[other_index]
              break if second.started_at > finish
              next unless probable_duplicate?(first, second)

              reasons[first.id] << :probable_duplicate
              reasons[second.id] << :probable_duplicate
            end
          end
        end
      end
      private_class_method :add_duplicate_reasons

      def probable_duplicate?(first, second)
        return false unless first.distance.positive? && second.distance.positive?

        overlap = [ first.started_at + first.duration, second.started_at + second.duration ].min -
          [ first.started_at, second.started_at ].max
        shorter = [ first.duration, second.duration ].min
        return false if shorter <= 0
        return false if overlap < DUPLICATE_MIN_OVERLAP_SECONDS || overlap < shorter * DUPLICATE_MIN_OVERLAP_RATIO

        difference = (first.distance - second.distance).abs
        difference <= DUPLICATE_MAX_DISTANCE_DIFFERENCE_METERS &&
          difference / [ first.distance, second.distance ].max.to_f <= DUPLICATE_MAX_DISTANCE_DIFFERENCE_RATIO
      end
      private_class_method :probable_duplicate?

      def limit_for(activity)
        return nil if activity.virtual

        family = Allure::Together::SportFamilies.family(activity.sport_slug)
        key = case family
        when "cycling", "running", "walking" then family.to_sym
        else
          case activity.sport_slug
          when "halfbike" then :cycling
          when "inline_skating" then :inline_skating
          when "mountaineering", "snowshoes" then :walking
          when "pool_swimming", "open_water_swimming" then :swimming
          when "rowing", "kayaking", "kayaking_whitewater", "canoeing", "canoeing_whitewater" then :paddling
          when "standup_paddleboarding" then :standup_paddleboarding
          when "swimrun" then :swimrun
          when "tennis_outdoor", "padel_outdoor" then :racket
          end
        end
        FAMILY_LIMITS[key]
      end
      private_class_method :limit_for
    end
  end
end
