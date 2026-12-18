# frozen_string_literal: true

module Segments
  # Creates a member's private route from a planned course read by the shared
  # catalog file reader (docs/dev/SEGMENTS.md §4.4). There is deliberately no
  # source workout: the route is a reference line, and the ordinary route
  # matcher attaches the member's past and future recordings to it.
  #
  # `import_key` is the caller's stable identity (a trail id, for example). A
  # missing key falls back to the geometry digest, so retrying the same file
  # cannot create a second route. Replaying an identical import returns the
  # existing row without changing its name, sport or efforts. Reusing a key for
  # a different geometry is refused rather than silently replacing a course
  # whose efforts may already exist.
  class PlannedRouteImporter
    class ImportConflict < StandardError
      attr_reader :segment

      def initialize(segment)
        @segment = segment
        super("The import key already names a route with different geometry")
      end
    end

    Result = Data.define(:segment, :status) do
      def success? = segment.persisted?
      def created? = status == :created
    end

    def initialize(user:, course:, import_key: nil)
      @user = user
      @course = course.with(kind: "route")
      @import_key = import_key.to_s.strip.presence
    end

    def call
      @user.with_lock do
        existing = existing_route
        if existing
          return Result.new(segment: existing, status: :unchanged) if existing.import_digest == @course.digest

          raise ImportConflict, existing
        end

        segment = @user.segments.new(attributes)
        segment.save
        Result.new(segment:, status: segment.persisted? ? :created : :invalid)
      end
    end

    private

    def key = @import_key || @course.digest

    def existing_route
      scope = @user.segments.where(kind: "route").where.not(import_key: nil)
      scope.find_by(import_key: key) || scope.find_by(import_digest: @course.digest)
    end

    def attributes
      # The measured reference line is shared with catalog imports. Ownership,
      # visibility and identity stay with this member import.
      Courses::CourseAttributes.new(@course).call.merge(
        visibility: "private",
        import_key: key,
        import_digest: @course.digest
      )
    end
  end
end
