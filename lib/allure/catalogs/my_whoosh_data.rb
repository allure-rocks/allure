# frozen_string_literal: true

module Allure
  module Catalogs
    # Turns the pinned mywhoosh-data GeoJSON and manifest into the bundled
    # MyWhoosh catalog document (docs/dev/CATALOGS.md §7). Development only,
    # through `bin/rails catalogs:mywhoosh`; the application reads the committed
    # result. Only worlds calibrated against Strava segments or FIT rides are
    # included. Event-only routes and lines with fewer than two points are left
    # out; coordinates already use `[longitude, latitude, altitude]` order and
    # are simplified without changing that order.
    module MyWhooshData
      KEY = "my_whoosh"
      CALIBRATED_METHODS = %w[strava fit].freeze
      SPORTS = %w[cycling_virtual running_virtual].freeze
      SIMPLIFY_TOLERANCE_METRES = 2.0

      class FormatError < StandardError; end

      module_function

      def document(geojson:, manifest:)
        features = array(geojson, "features", "geojson")
        worlds = array(manifest, "worlds", "manifest")
        version = string(manifest, "version", "manifest")
        methods = worlds.to_h do |world|
          [ string(world, "slug", "world"), string(world, "method", "world") ]
        end
        courses = features.filter_map { |feature| course(feature, methods) }
        {
          "key" => KEY,
          "name" => "MyWhoosh",
          "description" => nil,
          "platform" => "my_whoosh",
          "attribution" => "© MyWhoosh",
          "license" => "Proprietary, redistributed by permission",
          "source_url" => nil,
          "data_version" => version,
          "courses" => courses.sort_by { |course| course["key"] }
        }
      end

      def course(feature, methods)
        properties = hash(feature, "properties", "feature")
        geometry = hash(feature, "geometry", "feature")
        key = string(properties, "key", "feature")
        name = string(properties, "name", "feature")
        kind = string(properties, "kind", "feature")
        world = string(properties, "world", "feature")
        raise FormatError, "#{key}: unknown kind #{kind.inspect}" unless %w[segment route].include?(kind)
        raise FormatError, "#{key}: geometry is not a LineString" unless geometry["type"] == "LineString"

        points = array(geometry, "coordinates", key).map { |point| point(point, key) }
        return unless CALIBRATED_METHODS.include?(methods[world])
        return if properties["event_only"]
        return if points.length < 2

        coordinates = points.map { |longitude, latitude, _altitude| [ longitude, latitude ] }
        kept = Simplifier.indexes(coordinates, tolerance_metres: SIMPLIFY_TOLERANCE_METRES)
        {
          "key" => key,
          "name" => name,
          "kind" => kind,
          "sport" => (properties["sport"] if SPORTS.include?(properties["sport"])),
          "coordinates" => kept.map { |index| coordinates[index].map { it.round(6) } },
          "elevations" => kept.map { |index| points[index][2]&.round(1) }
        }
      end

      def point(value, key)
        unless value.is_a?(Array) && value.length >= 2 && value.first(2).all? { it.is_a?(Numeric) } &&
               (value[2].nil? || value[2].is_a?(Numeric))
          raise FormatError, "#{key}: malformed coordinate #{value.inspect}"
        end

        value
      end

      def hash(value, key, context)
        nested = value.is_a?(Hash) ? value[key] : nil
        raise FormatError, "#{context}: missing object #{key}" unless nested.is_a?(Hash)

        nested
      end

      def array(value, key, context)
        nested = value.is_a?(Hash) ? value[key] : nil
        raise FormatError, "#{context}: missing array #{key}" unless nested.is_a?(Array)

        nested
      end

      def string(value, key, context)
        nested = value.is_a?(Hash) ? value[key] : nil
        raise FormatError, "#{context}: missing string #{key}" unless nested.is_a?(String) && !nested.empty?

        nested
      end
    end
  end
end
