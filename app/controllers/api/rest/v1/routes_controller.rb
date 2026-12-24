# frozen_string_literal: true

module Api
  module Rest
    module V1
      # The member's saved routes (docs/dev/API.md). These are planning
      # references, not workout publications: every lookup is owner-scoped and
      # the GPX action returns the owner's unfiltered reference line.
      class RoutesController < BaseController
        ISO_OFFSET = /(Z|[+-]\d{2}:?\d{2})\z/

        require_scope "read", only: %i[index show gpx]
        require_scope "import", "write", only: :create
        idempotent only: :create

        def index
          since = updated_since
          scope = current_user.segments.where(kind: "route").includes(:sport)
          scope = scope.where("segments.updated_at > ?", since) if since
          render json: paginate(scope, column: :updated_at, direction: :desc,
                                       context: "routes:#{since&.iso8601}") { RouteSerializer.new(it).as_json }
        end

        def show
          route = owned_route
          return unless stale?(etag: [ route, "route" ])

          render json: RouteSerializer.new(route, detail: true).as_json
        end

        def gpx
          route = owned_route
          return unless stale?(etag: [ route, "gpx" ])

          send_data Allure::Courses::GpxBuilder.new(segment: route).call,
                    filename: "route-#{route.to_param}.gpx", type: "application/gpx+xml", disposition: "attachment"
        end

        def create
          file = params[:file]
          errors = upload_errors(file) + text_errors
          sport = requested_sport(errors)
          return render_validation(errors) if errors.any?

          parsed = read_file(file)
          return render_validation(file_errors(parsed)) unless valid_single_course?(parsed)

          course = corrected_course(parsed.courses.first, sport)
          result = Segments::PlannedRouteImporter.new(
            user: current_user, course:, import_key: params[:import_key]
          ).call
          return render_validation(field_errors(result.segment)) unless result.success?

          response.headers["Location"] = api_url("/api/rest/v1/routes/#{result.segment.to_param}")
          render json: RouteSerializer.new(result.segment, detail: true).as_json,
                 status: result.created? ? :created : :ok
        rescue Segments::PlannedRouteImporter::ImportConflict
          render_validation([ { field: "import_key", code: "geometry_changed",
                                detail: "This import key already names a route with different geometry." } ])
        end

        private

        def owned_route
          current_user.segments.where(kind: "route").includes(:sport).find_by_short_id!(params[:id])
        end

        def updated_since
          return if params[:updated_since].blank?

          value = params[:updated_since].to_s
          raise InvalidParameter, "updated_since" unless value.match?(ISO_OFFSET)

          Time.iso8601(value).in_time_zone
        rescue ArgumentError
          raise InvalidParameter, "updated_since"
        end

        def upload_errors(file)
          unless file.is_a?(ActionDispatch::Http::UploadedFile)
            return [ { field: "file", code: "required", detail: "Send one GPX file as file." } ]
          end
          if File.extname(file.original_filename.to_s).downcase != ".gpx"
            [ { field: "file", code: "not_gpx", detail: "Send a .gpx file." } ]
          elsif file.size.to_i > Allure::Courses::FileReader::MAX_BYTES
            [ { field: "file", code: "too_large", detail: "Send at most 5 MB in one file." } ]
          else
            []
          end
        end

        def text_errors
          errors = []
          { "name" => 120, "description" => 2_000, "import_key" => 255 }.each do |field, maximum|
            next unless params.key?(field)
            value = params[field]
            if !value.is_a?(String)
              errors << { field:, code: "invalid_type", detail: "#{field} must be a string." }
            elsif value.length > maximum
              errors << { field:, code: "too_long", detail: "#{field} must be at most #{maximum} characters." }
            end
          end
          errors
        end

        def requested_sport(errors)
          return if params[:sport].blank?

          unless params[:sport].is_a?(String)
            errors << { field: "sport", code: "invalid_type", detail: "sport must be a slug." }
            return
          end

          Sport.find_by(slug: params[:sport], active: true) || begin
            errors << { field: "sport", code: "unknown_sport", detail: "Unknown sport: #{params[:sport].inspect}." }
            nil
          end
        end

        def read_file(file)
          Allure::Courses::FileReader.read(file.tap(&:rewind), filename: file.original_filename)
        rescue Allure::Courses::FileReader::InvalidFileError => error
          @file_error = { field: "file", code: error.message, detail: "The GPX file could not be read (#{error.message})." }
          nil
        end

        def valid_single_course?(parsed)
          return false if parsed.nil?
          return true if parsed.courses.length == 1 && parsed.rejections.empty?

          false
        end

        def file_errors(parsed)
          return [ @file_error ] if parsed.nil?

          errors = parsed.rejections.map do |rejection|
            label = rejection.name ? "The track #{rejection.name.inspect}" : "Track #{rejection.position + 1}"
            { field: "file", code: rejection.reason, detail: "#{label} was refused (#{rejection.reason})." }
          end
          if parsed.courses.length != 1
            errors << { field: "file", code: "one_route",
                        detail: "Send exactly one valid GPX track or route." }
          end
          errors.presence || [ { field: "file", code: "one_route", detail: "Send exactly one valid GPX track or route." } ]
        end

        def corrected_course(course, sport)
          course.with(
            name: params[:name].presence || course.name,
            description: params.key?(:description) ? params[:description].presence : course.description,
            sport_slug: params.key?(:sport) ? sport&.slug : course.sport_slug
          )
        end
      end
    end
  end
end
