# frozen_string_literal: true

module Allure
  module YearReview
    # A bounded, box-relative SVG projection of one owner's workout. Recording
    # segments remain separate paths and no source coordinate appears in the
    # result. The projection and simplification mirror the tile-less route
    # renderer, without involving image processing or a basemap.
    class Track
      WIDTH = 1_200
      HEIGHT = 675
      PADDING = 56
      MAX_POINTS = 600

      Result = Data.define(:paths, :points_count, :width, :height, :view_box)

      def initialize(workout, width: WIDTH, height: HEIGHT, padding: PADDING, max_points: MAX_POINTS)
        @workout = workout
        @width = Float(width)
        @height = Float(height)
        @padding = Float(padding)
        @max_points = Integer(max_points)
        raise ArgumentError, "invalid track canvas" unless @width.positive? && @height.positive? &&
          @padding >= 0 && (@width - (2 * @padding)).positive? && (@height - (2 * @padding)).positive?
        raise ArgumentError, "invalid track point budget" if @max_points < 2
      end

      def call
        return unless @workout.positioned?

        segments = source_segments
        return if segments.empty? || (segments.length * 2) > @max_points

        simplified = simplify(project(unwrap_longitudes(segments)))
        return unless simplified

        fitted = fit(simplified)
        return unless fitted

        Result.new(
          paths: fitted.map { |segment| path(segment) }.freeze,
          points_count: fitted.sum(&:length),
          width: @width,
          height: @height,
          view_box: view_box(fitted)
        ).freeze
      end

      private

      def source_segments
        @workout.track_segments.filter_map do |segment|
          next unless segment.positioned?

          points = segment.geom.points.map { |point| [ point.x, point.y ] }
          points if points.length >= 2
        end
      end

      def unwrap_longitudes(segments)
        previous_longitude = nil
        previous_unwrapped = nil

        segments.map do |segment|
          segment.map do |longitude, latitude|
            unwrapped = if previous_longitude
              previous_unwrapped + Allure::Gpx::Geo.normalize_longitude_delta(longitude - previous_longitude)
            else
              longitude
            end
            previous_longitude = longitude
            previous_unwrapped = unwrapped
            [ unwrapped, latitude ]
          end
        end
      end

      def project(segments)
        points = segments.flatten(1)
        mean_latitude = points.sum { it[1] } / points.length
        reference_longitude = points.first[0]
        longitude_scale = Math.cos(Allure::Gpx::Geo.to_radians(mean_latitude))

        segments.map do |segment|
          segment.map do |longitude, latitude|
            x = Allure::Gpx::Geo::EARTH_RADIUS_METRES *
                Allure::Gpx::Geo.to_radians(longitude - reference_longitude) * longitude_scale
            y = Allure::Gpx::Geo::EARTH_RADIUS_METRES * Allure::Gpx::Geo.to_radians(latitude - mean_latitude)
            [ x, y ]
          end
        end
      end

      def simplify(segments)
        return segments if segments.sum(&:length) <= @max_points

        tolerance = 1.0
        64.times do
          simplified = segments.map { |segment| ramer_douglas_peucker(segment, tolerance) }
          return simplified if simplified.sum(&:length) <= @max_points

          tolerance *= 2
        end
        nil
      end

      def ramer_douglas_peucker(points, tolerance)
        return points if points.length <= 2

        kept = Array.new(points.length, false)
        kept[0] = true
        kept[-1] = true
        ranges = [ [ 0, points.length - 1 ] ]

        until ranges.empty?
          first_index, last_index = ranges.pop
          farthest_index = nil
          farthest_distance = -1.0

          ((first_index + 1)...last_index).each do |index|
            distance = perpendicular_distance(points[index], points[first_index], points[last_index])
            next unless distance > farthest_distance

            farthest_distance = distance
            farthest_index = index
          end
          next unless farthest_distance > tolerance

          kept[farthest_index] = true
          ranges << [ farthest_index, last_index ]
          ranges << [ first_index, farthest_index ]
        end

        points.each_index.filter_map { |index| points[index] if kept[index] }
      end

      def perpendicular_distance(point, line_start, line_end)
        delta_x = line_end[0] - line_start[0]
        delta_y = line_end[1] - line_start[1]
        length_squared = (delta_x**2) + (delta_y**2)
        return Math.hypot(point[0] - line_start[0], point[1] - line_start[1]) if length_squared.zero?

        ratio = (((point[0] - line_start[0]) * delta_x) + ((point[1] - line_start[1]) * delta_y)) / length_squared
        ratio = ratio.clamp(0.0, 1.0)
        projected_x = line_start[0] + (ratio * delta_x)
        projected_y = line_start[1] + (ratio * delta_y)
        Math.hypot(point[0] - projected_x, point[1] - projected_y)
      end

      def fit(segments)
        points = segments.flatten(1)
        min_x, max_x = points.map(&:first).minmax
        min_y, max_y = points.map(&:last).minmax
        delta_x = max_x - min_x
        delta_y = max_y - min_y
        return unless delta_x.positive? || delta_y.positive?

        inner_width = @width - (2 * @padding)
        inner_height = @height - (2 * @padding)
        scale_x = delta_x.positive? ? inner_width / delta_x : Float::INFINITY
        scale_y = delta_y.positive? ? inner_height / delta_y : Float::INFINITY
        scale = [ scale_x, scale_y ].min
        return unless scale.positive? && scale.finite?

        offset_x = @padding + ((inner_width - (delta_x * scale)) / 2.0)
        offset_y = @padding + ((inner_height - (delta_y * scale)) / 2.0)
        segments.map do |segment|
          segment.map do |x, y|
            [ offset_x + ((x - min_x) * scale), offset_y + ((max_y - y) * scale) ]
          end
        end
      end

      # Crop to the drawn geometry rather than the canvas so a north/south route
      # keeps its detail on a phone instead of shrinking into a wide viewBox.
      def view_box(segments)
        points = segments.flatten(1)
        min_x, max_x = points.map(&:first).minmax
        min_y, max_y = points.map(&:last).minmax
        margin = 40.0
        [ min_x - margin, min_y - margin,
          (max_x - min_x) + (2 * margin), (max_y - min_y) + (2 * margin) ]
          .map { |value| format("%.2f", value) }.join(" ")
      end

      def path(segment)
        coordinates = segment.map { |x, y| format("%.2f %.2f", x, y) }
        "M #{coordinates.join(' L ')}"
      end
    end
  end
end
