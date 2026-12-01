# frozen_string_literal: true

# A route is now matched inside the recording rather than across the whole of
# it (docs/dev/SEGMENTS.md §4.4). Every stored route effort was computed under
# the whole-recording rule, so each active route is replayed once: member routes
# through Segments::BackfillSegmentJob, catalog routes through one
# Catalogs::BackfillJob per catalog so each recording is examined once.
#
# Bumping Matcher::VERSION alone only replaces the efforts of recordings that
# are matched again; without this backfill an old outing keeps its v4 efforts
# forever. Solid Queue lives in another database, so the enqueue happens outside
# the DDL transaction: a failed enqueue leaves the migration unapplied and
# retrying it is safe. A fresh install has no route to enqueue.
class ReconcileExistingRouteMatches < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    routes = select_all(<<~SQL.squish)
      SELECT id, catalog_id
      FROM segments
      WHERE kind = 'route' AND active
      ORDER BY id
    SQL
    return if routes.empty?

    routes.reject { |route| route["catalog_id"] }.each do |route|
      segment = Segment.find_by(id: route["id"])
      enqueue(Segments::BackfillSegmentJob, segment) if segment
    end

    routes.select { |route| route["catalog_id"] }.group_by { |route| route["catalog_id"] }.each do |catalog_id, courses|
      catalog = CourseCatalog.find_by(id: catalog_id)
      next unless catalog&.active?

      enqueue(Catalogs::BackfillJob, catalog, segment_ids: courses.map { |course| course["id"] })
    end
  end

  def down
    # Derived-data reconciliation has no inverse. Stored efforts are recomputed;
    # removing the freshly recognized ones would lose history.
  end

  private

  def enqueue(job, *arguments, **options)
    queued = job.set(priority: BacklogPriority::PRIORITY).perform_later(*arguments, **options)
    return if queued&.successfully_enqueued?

    raise ActiveRecord::MigrationError, "Could not enqueue the route reconciliation; retry the migration."
  end
end
