# frozen_string_literal: true

module Admin
  # Fills a local catalog from a GPX or GeoJSON file (docs/dev/CATALOGS.md §6),
  # in two steps: the upload answers a redirect to a preview page that parses
  # the file without writing anything, then the operator confirms with their
  # corrections. The preview is a GET, because Turbo Drive rejects a form
  # response that renders instead of redirecting. The file waits between the
  # two steps as an unattached blob, purged on confirmation or after a day.
  class CatalogImportsController < BaseController
    BLOB_PURPOSE = :catalog_import
    BLOB_LIFETIME = 1.day

    before_action :set_catalog

    def create
      file = params[:file]
      unless file.respond_to?(:read)
        redirect_to admin_catalog_path(@catalog), alert: t("admin.catalogs.import.errors.missing")
        return
      end
      if file.size > Allure::Courses::FileReader::MAX_BYTES
        redirect_to admin_catalog_path(@catalog), alert: t("admin.catalogs.import.errors.too_large")
        return
      end

      # Parse once here, so a file the reader refuses is refused before it is
      # stored; the preview parses the stored copy again.
      Allure::Courses::FileReader.read(file.tap(&:rewind), filename: file.original_filename)
      file.rewind
      blob = ActiveStorage::Blob.create_and_upload!(io: file, filename: file.original_filename.to_s.first(120),
                                                    content_type: file.content_type)
      ActiveStorage::PurgeJob.set(wait: BLOB_LIFETIME).perform_later(blob)
      redirect_to admin_catalog_import_preview_path(@catalog, blob: blob.signed_id(purpose: BLOB_PURPOSE, expires_in: BLOB_LIFETIME))
    rescue Allure::Courses::FileReader::InvalidFileError => error
      redirect_to admin_catalog_path(@catalog), alert: t("admin.catalogs.import.errors.#{error.message}")
    end

    def preview
      blob = import_blob
      @result = read(blob)
      @blob_token = params[:blob].to_s
      @plans = Catalogs::Apply.new(catalog: @catalog, courses: @result.courses).preview
      @sports = sport_choices
      render :preview
    rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
      redirect_to admin_catalog_path(@catalog), alert: t("admin.catalogs.import.errors.expired")
    rescue Allure::Courses::FileReader::InvalidFileError => error
      redirect_to admin_catalog_path(@catalog), alert: t("admin.catalogs.import.errors.#{error.message}")
    end

    def confirm
      blob = ActiveStorage::Blob.find_signed!(params[:blob].to_s, purpose: BLOB_PURPOSE)
      courses = corrected(read(blob).courses)
      applied = Catalogs::Apply.new(catalog: @catalog, courses:).call
      blob.purge_later
      Audit.record(actor: current_user, action: :catalog_imported, subject: @catalog,
                   metadata: { "key" => @catalog.key, "created" => applied.created, "updated" => applied.updated,
                               "replaced" => applied.replaced, "unchanged" => applied.unchanged })
      redirect_to admin_catalog_path(@catalog), notice: import_notice(applied)
    rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
      redirect_to admin_catalog_path(@catalog), alert: t("admin.catalogs.import.errors.expired")
    rescue Allure::Courses::FileReader::InvalidFileError => error
      redirect_to admin_catalog_path(@catalog), alert: t("admin.catalogs.import.errors.#{error.message}")
    end

    private

    def import_notice(applied)
      created = applied.created
      updated = applied.updated
      replaced = applied.replaced
      return t("admin.catalogs.import.flash.nothing_new") if [ created, updated, replaced ].all?(&:zero?)

      t("admin.catalogs.import.flash.applied",
        summary: helpers.counted_parts("admin.catalogs.import.flash.parts", created:, updated:, replaced:))
    end

    def set_catalog
      @catalog = CourseCatalog.find_by!(key: params[:catalog_key])
      raise ActiveRecord::RecordNotFound unless @catalog.local?
    end

    def import_blob
      ActiveStorage::Blob.find_signed!(params[:blob].to_s, purpose: BLOB_PURPOSE)
    end

    def read(blob)
      blob.open { |io| Allure::Courses::FileReader.read(io, filename: blob.filename.to_s) }
    end

    # The operator's corrections, by position in the file: a course left
    # unchecked is skipped; the name, kind and sport replace the file's.
    def corrected(courses)
      entries = params.fetch(:courses, {})
      courses.each_with_index.filter_map do |course, index|
        entry = entries[index.to_s]
        next course unless entry.respond_to?(:[])
        next if entry[:include] == "0"

        name = entry[:name].to_s.strip.first(120).presence || course.name
        kind = Allure::Courses::Course::KINDS.include?(entry[:kind]) ? entry[:kind] : course.kind
        sport = sport_choices.any? { |sport_choice| sport_choice.slug == entry[:sport] } ? entry[:sport] : nil
        course.with(name:, kind:, sport_slug: sport)
      end
    end

    # A virtual catalog offers its virtual sports, a real one every other.
    def sport_choices
      @sport_choices ||= Sport.where(active: true, virtual: @catalog.virtual?).order(:position).to_a
    end
  end
end
