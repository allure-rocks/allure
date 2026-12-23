# frozen_string_literal: true

module Api
  module Rest
    module V1
      # A member's saved route (docs/dev/API.md). The list form carries the
      # facts a planner needs for deduplication, including the caller's import
      # identity; the detail form adds the free text. Geometry is served
      # separately as GPX, never embedded in this JSON representation.
      class RouteSerializer
        def initialize(route, detail: false)
          @route = route
          @detail = detail
        end

        def as_json(*)
          route = @route
          body = {
            id: route.to_param,
            name: route.name,
            sport: route.sport&.slug,
            distance: Formats.number(route.distance),
            ascent: Formats.number(route.ascent),
            descent: Formats.number(route.descent),
            min_elevation: Formats.number(route.min_elevation),
            max_elevation: Formats.number(route.max_elevation),
            average_grade: Formats.number(route.average_grade),
            match_tolerance_meters: route.match_tolerance_meters,
            active: route.active,
            imported: route.import_digest.present?,
            import_key: route.import_key,
            created_at: Formats.time(route.created_at),
            updated_at: Formats.time(route.updated_at),
            links: links
          }
          return body unless @detail

          body.merge(description: route.description)
        end

        private

        def links
          base = Allure::Federation.config.base_url
          path = "/api/rest/v1/routes/#{@route.to_param}"
          {
            self: "#{base}#{path}",
            gpx: "#{base}#{path}/gpx",
            web: "#{base}/segments/#{@route.to_param}"
          }
        end
      end
    end
  end
end
