# frozen_string_literal: true

require "json"

module Allure
  module Catalogs
    # The catalogs shipped with Allure (docs/dev/CATALOGS.md §7): one pinned
    # JSON document per catalog under this directory, generated in development
    # and committed. Nothing is downloaded at runtime.
    module Bundled
      DIRECTORY = File.expand_path(__dir__)

      Definition = Data.define(:key, :name, :description, :platform, :attribution, :license, :source_url,
                               :data_version, :courses)

      module_function

      def all(directory: DIRECTORY)
        Dir[File.join(directory, "*.json")].sort.map { |path| load(path) }
      end

      def load(path)
        document = JSON.parse(File.read(path))
        Definition.new(
          key: document.fetch("key"),
          name: document.fetch("name"),
          description: document["description"],
          platform: document["platform"],
          attribution: document["attribution"],
          license: document["license"],
          source_url: document["source_url"],
          data_version: document.fetch("data_version"),
          courses: document.fetch("courses").map { |entry| course(entry) }
        )
      end

      def course(entry)
        Allure::Courses::Course.new(
          key: entry.fetch("key"),
          name: entry.fetch("name"),
          description: entry["description"],
          kind: entry.fetch("kind"),
          sport_slug: entry["sport"],
          match_tolerance_meters: entry["match_tolerance_meters"],
          coordinates: entry.fetch("coordinates"),
          elevations: entry["elevations"]
        )
      end
    end
  end
end
