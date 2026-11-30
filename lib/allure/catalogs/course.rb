# frozen_string_literal: true

require "digest"
require "json"

module Allure
  module Catalogs
    # One reference course of a catalog, before persistence
    # (docs/dev/CATALOGS.md): framework-independent, built by the file readers
    # and by the bundled data, applied by Catalogs::Apply. Coordinates are
    # `[longitude, latitude]`; `elevations` runs parallel to them, nil where a
    # point has none.
    class Course < Data.define(:key, :name, :description, :kind, :sport_slug, :match_tolerance_meters,
                               :coordinates, :elevations)
      KINDS = %w[segment route loop].freeze
      KEY_LENGTH = 120

      def initialize(key:, name:, coordinates:, description: nil, kind: "segment", sport_slug: nil,
                     match_tolerance_meters: nil, elevations: nil)
        coordinates = coordinates.map { |longitude, latitude| [ Float(longitude), Float(latitude) ] }.freeze
        elevations = (elevations || Array.new(coordinates.length)).map { |value| value.nil? ? nil : Float(value) }.freeze
        super(key: key.to_s, name: name.to_s, description:, kind: kind.to_s, sport_slug: sport_slug.presence,
              match_tolerance_meters:, coordinates:, elevations:)
      end

      # A stable key from a free name: lowercase ASCII words joined by dashes.
      def self.key_for(name)
        value = name.to_s.unicode_normalize(:nfkd).encode("ASCII", undef: :replace, invalid: :replace, replace: "")
        value.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "").first(KEY_LENGTH).presence || "course"
      end

      # Distances between consecutive points, in metres.
      def step_distances
        coordinates.each_cons(2).map do |(longitude_a, latitude_a), (longitude_b, latitude_b)|
          Allure::Gpx::Geo.horizontal_distance(latitude_a, longitude_a, latitude_b, longitude_b)
        end
      end

      def distance = step_distances.sum

      # `[latitude_min, longitude_min, latitude_max, longitude_max]`, the
      # order `segments.bounds` stores.
      def bounds
        latitudes = coordinates.map(&:last)
        longitudes = coordinates.map(&:first)
        [ latitudes.min, longitudes.min, latitudes.max, longitudes.max ]
      end

      # The identity of the reference geometry: a changed line is a different
      # course, whose efforts must not mix with the previous one's.
      def digest
        Digest::SHA256.hexdigest(JSON.generate(coordinates.map { |point| point.map { it.round(6) } }))
      end

      def valid_kind? = KINDS.include?(kind)
    end
  end
end
