# frozen_string_literal: true

require "nokogiri"

module Allure
  module Courses
    # The owner's reference line as a planned GPX track. Unlike a workout
    # publication export, this builder applies no privacy-zone filtering: the
    # caller has already authenticated as the course owner. It emits no
    # timestamps, so the result is suitable for a planning tool.
    class GpxBuilder
      GPX_NAMESPACE = "http://www.topografix.com/GPX/1/1"

      def initialize(segment:)
        @segment = segment
      end

      def call
        Nokogiri::XML::Builder.new(encoding: "UTF-8") do |xml|
          xml.gpx(version: "1.1", creator: "Allure", xmlns: GPX_NAMESPACE) do
            xml.trk do
              xml.name(@segment.name)
              xml.desc(@segment.description) if @segment.description.present?
              xml.trkseg do
                coordinates.each_with_index do |(longitude, latitude), index|
                  elevation = elevation_at(distances[index])
                  xml.trkpt(lat: format_coordinate(latitude), lon: format_coordinate(longitude)) do
                    xml.ele(format_elevation(elevation)) unless elevation.nil?
                  end
                end
              end
            end
          end
        end.to_xml
      end

      private

      def coordinates
        @coordinates ||= @segment.geom.points.map { [ it.x, it.y ] }
      end

      def distances
        @distances ||= begin
          total = 0.0
          [ 0.0 ] + coordinates.each_cons(2).map do |(longitude_a, latitude_a), (longitude_b, latitude_b)|
            total += Allure::Gpx::Geo.horizontal_distance(latitude_a, longitude_a, latitude_b, longitude_b)
          end
        end
      end

      def profile
        @profile ||= Allure::Segments::ElevationProfile.points(@segment)
      end

      # The stored profile is a bounded snapshot, not necessarily one entry per
      # geometry point. Interpolate between its neighbouring distances rather
      # than dropping the elevation or changing the line's points.
      def elevation_at(distance)
        return if profile.empty?
        return profile.first[:elevation] if distance <= profile.first[:distance]
        return profile.last[:elevation] if distance >= profile.last[:distance]

        upper_index = profile.index { |point| point[:distance] >= distance }
        return if upper_index.nil? || upper_index.zero?

        lower = profile[upper_index - 1]
        upper = profile[upper_index]
        return if lower[:elevation].nil? || upper[:elevation].nil?
        return upper[:elevation] if upper[:distance] == lower[:distance]

        ratio = (distance - lower[:distance]) / (upper[:distance] - lower[:distance])
        lower[:elevation] + ratio * (upper[:elevation] - lower[:elevation])
      end

      def format_coordinate(value) = format("%.7f", value)
      def format_elevation(value) = format("%.2f", value)
    end
  end
end
