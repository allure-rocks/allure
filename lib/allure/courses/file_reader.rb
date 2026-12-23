# frozen_string_literal: true

require "json"
require "nokogiri"

module Allure
  module Courses
    # Reads a planned-course file for a member or an operator's catalog
    # (docs/dev/CATALOGS.md §6): each GPX `<trk>` or `<rte>`, or each GeoJSON
    # LineString or MultiLineString, is one course. Never saves anything. A course
    # the limits refuse is reported beside the accepted ones; a file the reader
    # cannot read raises InvalidFileError.
    module FileReader
      MAX_BYTES = 5 * 1024 * 1024
      MAX_COURSES = 200
      MAX_POINTS = 20_000
      # Rounding and road snapping can put both ends of a junction a few metres
      # apart.
      JUNCTION_TOLERANCE_METERS = 10.0

      class InvalidFileError < StandardError; end

      Rejection = Data.define(:position, :name, :reason)
      Result = Data.define(:courses, :rejections)

      Candidate = Data.define(:name, :description, :key, :kind, :sport_slug, :parts)

      module_function

      def read(io, filename:)
        data = io.read(MAX_BYTES + 1).to_s
        raise InvalidFileError, "too_large" if data.bytesize > MAX_BYTES

        candidates = File.extname(filename.to_s).downcase == ".gpx" || data.lstrip.start_with?("<") ? gpx(data) : geojson(data)
        raise InvalidFileError, "no_course" if candidates.empty?
        raise InvalidFileError, "too_many_courses" if candidates.length > MAX_COURSES

        build(candidates)
      end

      def build(candidates)
        courses = []
        rejections = []
        candidates.each_with_index do |candidate, position|
          candidate = candidate.with(parts: join_parts(candidate.parts))
          name = candidate.name.to_s.strip.first(120).presence
          reason = rejection_reason(candidate)
          if reason
            rejections << Rejection.new(position:, name:, reason:)
            next
          end

          points = candidate.parts.first
          courses << Course.new(
            key: candidate.key.presence || Course.key_for(name),
            name: name || "#{position + 1}",
            description: candidate.description.to_s.strip.first(2_000).presence,
            kind: candidate.kind.presence || "segment",
            sport_slug: candidate.sport_slug,
            coordinates: points.map { |point| point.first(2) },
            elevations: points.map { |point| point[2] }
          )
        end
        Result.new(courses: deduplicate(courses, rejections), rejections:)
      end

      def rejection_reason(candidate)
        return "multiple_parts" if candidate.parts.length > 1

        points = candidate.parts.first.to_a
        return "too_few_points" if points.length < 2
        return "too_many_points" if points.length > MAX_POINTS
        return "invalid_coordinates" unless points.all? { |point| valid_point?(point) }
        return "invalid_kind" if candidate.kind.present? && !Course::KINDS.include?(candidate.kind)

        "zero_length" if points.each_cons(2).all? { |a, b| a.first(2) == b.first(2) }
      end

      def join_parts(parts)
        parts.each_with_object([]) do |part, joined|
          if joined.any? && touching?(joined.last.last, part.first)
            duplicate = joined.last.last.first(2) == part.first.first(2)
            joined.last.concat(duplicate ? part.drop(1) : part)
          else
            joined << part.dup
          end
        end
      end

      def touching?(first, second)
        return false unless valid_point?(first) && valid_point?(second)

        Allure::Gpx::Geo.horizontal_distance(first[1], first[0], second[1], second[0]) <= JUNCTION_TOLERANCE_METERS
      end

      def valid_point?(point)
        longitude, latitude, elevation = point
        longitude.is_a?(Numeric) && latitude.is_a?(Numeric) &&
          longitude.to_f.finite? && latitude.to_f.finite? &&
          longitude.between?(-180, 180) && latitude.between?(-90, 90) &&
          (elevation.nil? || (elevation.is_a?(Numeric) && elevation.to_f.finite?))
      end

      # Two courses of one file never share a key: the later one is refused.
      def deduplicate(courses, rejections)
        seen = {}
        courses.each_with_index.filter_map do |course, position|
          if seen[course.key]
            rejections << Rejection.new(position:, name: course.name, reason: "duplicate_key")
            next
          end

          seen[course.key] = true
          course
        end
      end

      # Each `<trk>` (its `<trkseg>` parts) and each `<rte>` becomes one
      # candidate. Parsing is non-networked, as for workout files.
      def gpx(data)
        candidates = []
        current = nil
        part = nil
        text = nil
        point = nil
        reader = Nokogiri::XML::Reader(data, nil, nil, Nokogiri::XML::ParseOptions::NONET)
        reader.each do |node|
          case node.node_type
          when Nokogiri::XML::Reader::TYPE_ELEMENT
            case node.local_name
            when "trk", "rte"
              current = { name: nil, description: nil, parts: [] }
              part = node.local_name == "rte" ? [] : nil
            when "trkseg" then part = [] if current
            when "trkpt", "rtept"
              next unless current && part

              point = [ coordinate(node.attribute("lon")), coordinate(node.attribute("lat")), nil ]
              part << point
            when "name", "desc", "ele" then text = +""
            end
          when Nokogiri::XML::Reader::TYPE_TEXT, Nokogiri::XML::Reader::TYPE_CDATA
            text << node.value if text
          when Nokogiri::XML::Reader::TYPE_END_ELEMENT
            case node.local_name
            when "ele"
              point[2] = Float(text, exception: false) if point
            when "name"
              current[:name] ||= text if current && point.nil?
            when "desc"
              current[:description] ||= text if current && point.nil?
            when "trkpt", "rtept" then point = nil
            when "trkseg"
              current[:parts] << part if current && part&.any?
              part = nil
            when "trk", "rte"
              current[:parts] << part if node.local_name == "rte" && part&.any?
              if current
                candidates << Candidate.new(name: current[:name], description: current[:description], key: nil,
                                            kind: nil, sport_slug: nil, parts: current[:parts])
              end
              current = nil
              part = nil
            end
            text = nil unless %w[trkpt rtept].include?(node.local_name)
          end
        end
        raise InvalidFileError, "malformed" if reader.errors.any?

        candidates
      rescue Nokogiri::XML::SyntaxError
        raise InvalidFileError, "malformed"
      end

      def coordinate(value) = Float(value, exception: false)

      # A LineString or MultiLineString, a Feature carrying one, or a
      # FeatureCollection of them. `properties.name`, `description`, `key`,
      # `kind` and `sport` are read when present.
      def geojson(data)
        document = JSON.parse(data)
        features = case document["type"]
        when "FeatureCollection" then Array(document["features"])
        when "Feature" then [ document ]
        when "LineString", "MultiLineString" then [ { "type" => "Feature", "geometry" => document, "properties" => {} } ]
        else raise InvalidFileError, "malformed"
        end

        features.filter_map do |feature|
          next unless feature.is_a?(Hash)

          geometry = feature["geometry"]
          next unless geometry.is_a?(Hash) && %w[LineString MultiLineString].include?(geometry["type"])

          properties = feature["properties"].is_a?(Hash) ? feature["properties"] : {}
          lines = geometry["type"] == "LineString" ? [ geometry["coordinates"] ] : Array(geometry["coordinates"])
          Candidate.new(
            name: properties["name"]&.to_s, description: properties["description"]&.to_s,
            key: properties["key"].to_s.strip.first(Course::KEY_LENGTH).presence,
            kind: properties["kind"]&.to_s, sport_slug: properties["sport"]&.to_s.presence,
            parts: lines.map { |line| Array(line).map { |point| Array(point).first(3) } }
          )
        end
      rescue JSON::ParserError
        raise InvalidFileError, "malformed"
      end
    end
  end
end
