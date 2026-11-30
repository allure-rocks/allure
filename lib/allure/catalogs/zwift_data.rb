# frozen_string_literal: true

require "json"

module Allure
  module Catalogs
    # Turns an unpacked `zwift-data` npm package into the bundled Zwift catalog
    # document (docs/dev/CATALOGS.md §7). Development only, through
    # `bin/rails catalogs:zwift`; the application reads the committed result.
    #
    # The package ships its metadata as JavaScript arrays mapped onto named
    # fields, and one stream module per route and segment (`latlng`,
    # `distance`, `altitude`). Both are plain literals once `undefined`, bare
    # object keys and trailing commas are normalised, so they are read as JSON
    # rather than executed. Event-only routes and entries without a stream are
    # left out; coordinates turn from `[latitude, longitude]` into
    # `[longitude, latitude]` and are simplified.
    module ZwiftData
      KEY = "zwift"
      SIMPLIFY_TOLERANCE_METRES = 2.0
      SPORTS = { "cycling" => "cycling_virtual", "running" => "running_virtual" }.freeze

      class FormatError < StandardError; end

      module_function

      def document(package_dir:, version:)
        routes = records(File.join(package_dir, "lib/routes.js"), "routes")
        segments = records(File.join(package_dir, "lib/segments.js"), "segments")
        courses = segments.filter_map { |entry| segment_course(package_dir, entry) } +
                  routes.filter_map { |entry| route_course(package_dir, entry) }
        {
          "key" => KEY,
          "name" => "Zwift",
          "description" => nil,
          "platform" => "zwift",
          "attribution" => "© Zwift · zwift-data",
          "license" => "MIT",
          "source_url" => "https://github.com/andipaetzold/zwift-data",
          "data_version" => version,
          "courses" => courses.sort_by { |course| course["key"] }
        }
      end

      def segment_course(package_dir, entry)
        stream = stream(package_dir, "segments", entry.fetch("slug")) or return

        course("segments/#{entry.fetch('slug')}", entry.fetch("name"), "segment", nil, stream)
      end

      def route_course(package_dir, entry)
        return if entry["eventOnly"]

        stream = stream(package_dir, "routes", entry.fetch("slug")) or return
        sports = Array(entry["sports"]).filter_map { |sport| SPORTS[sport] }.uniq
        course("routes/#{entry.fetch('slug')}", entry.fetch("name"), "route", (sports.first if sports.one?), stream)
      end

      def course(key, name, kind, sport, stream)
        coordinates = stream.fetch("latlng").map { |latitude, longitude| [ longitude, latitude ] }
        elevations = stream.fetch("altitude")
        return if coordinates.length < 2

        kept = Simplifier.indexes(coordinates, tolerance_metres: SIMPLIFY_TOLERANCE_METRES)
        {
          "key" => key,
          "name" => name,
          "kind" => kind,
          "sport" => sport,
          "coordinates" => kept.map { |index| coordinates[index].map { it.round(6) } },
          "elevations" => kept.map { |index| elevations[index]&.round(1) }
        }
      end

      # The named records of a metadata module: the field order is the
      # destructuring list of its `.map(([…]) => …)`.
      def records(path, name)
        source = File.read(path)
        fields = source[/\.map\(\(\[(.*?)\]\)\s*=>/m, 1] or raise FormatError, "#{name}: no field list"
        fields = fields.split(",").map(&:strip).reject(&:empty?)
        literal = source[/export const #{name} = (\[.*\])\s*\.map\(/m, 1] or raise FormatError, "#{name}: no literal"
        JSON.parse(normalise(literal)).map { |values| fields.zip(values).to_h }
      end

      def stream(package_dir, group, slug)
        path = File.join(package_dir, "lib/streams", group, "#{slug}.js")
        return unless File.exist?(path)

        source = File.read(path)
        %w[latlng distance altitude].to_h do |series|
          literal = source[/export const #{series} = (\[.*?\]);/m, 1] or raise FormatError, "#{slug}: no #{series}"
          [ series, JSON.parse(normalise(literal)) ]
        end
      end

      def normalise(literal)
        literal
          .gsub(/\bundefined\b/, "null")
          .gsub(/([{,]\s*)([A-Za-z_][A-Za-z0-9_]*)\s*:/) { "#{Regexp.last_match(1)}\"#{Regexp.last_match(2)}\":" }
          .gsub(/,(\s*[\]}])/) { Regexp.last_match(1) }
      end
    end
  end
end
