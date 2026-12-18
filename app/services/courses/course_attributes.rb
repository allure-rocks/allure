# frozen_string_literal: true

module Courses
  # The measured attributes of one reference line: geometry, length, shape
  # signature, elevation figures and profile, and the matching defaults of its
  # kind. Ownership, visibility and catalog or import identity are added by the
  # caller, so catalog and member imports share only the geometry contract.
  class CourseAttributes
    ProfilePoint = Data.define(:distance, :elevation)

    def initialize(course)
      @course = course
    end

    def call
      coordinates = @course.coordinates
      elevations = @course.elevations
      distance = @course.distance
      ascent, descent = Allure::Gpx::Elevation.ascent_and_descent(elevations)
      factory = RGeo::Geographic.spherical_factory(srid: 4326)
      {
        name: @course.name,
        description: @course.description,
        kind: @course.kind,
        sport: sport,
        active: true,
        match_tolerance_meters: tolerance,
        matcher_version: Allure::Segments::Matcher::VERSION,
        geom: factory.line_string(coordinates.map { |longitude, latitude| factory.point(longitude, latitude) }),
        start_point: factory.point(*coordinates.first),
        end_point: factory.point(*coordinates.last),
        bounds: @course.bounds,
        distance:,
        ascent: (ascent if elevations.any?),
        descent: (descent if elevations.any?),
        min_elevation: Allure::Gpx::Elevation.minimum(elevations),
        max_elevation: Allure::Gpx::Elevation.maximum(elevations),
        elevation_profile: Allure::Segments::ElevationProfile.dump(profile_points),
        average_grade: Allure::Segments::Grade.from_elevations(elevations, distance:),
        signature: Allure::Geometry::ShapeSignature.compute(coordinates)
      }
    end

    private

    # An unknown slug reads as every sport rather than refusing the course;
    # the import preview shows which sport each course takes.
    def sport
      @course.sport_slug && Sport.find_by(slug: @course.sport_slug)
    end

    def tolerance
      value = Integer(@course.match_tolerance_meters, exception: false)
      return value.clamp(5, 100) if value

      @course.kind == "route" ? Segments::Creator::ROUTE_MATCH_TOLERANCE_METERS : Segments::Creator::DEFAULT_MATCH_TOLERANCE_METERS
    end

    def profile_points
      cumulative = 0.0
      distances = [ 0.0 ] + @course.step_distances.map { |step| cumulative += step }
      distances.zip(@course.elevations).map { |distance, elevation| ProfilePoint.new(distance:, elevation:) }
    end
  end
end
