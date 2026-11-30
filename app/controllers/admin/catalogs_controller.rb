# frozen_string_literal: true

module Admin
  # Course catalogs (docs/dev/CATALOGS.md §6): the operator creates a local
  # catalog, fills it from files, edits or removes its courses, switches any
  # catalog on or off, and deletes a local one. A bundled catalog is only
  # switched on or off. Every mutation is audited, with aggregate metadata.
  class CatalogsController < BaseController
    before_action :set_catalog, except: %i[index new create]
    before_action :require_local, only: %i[edit update destroy]

    def index
      @catalogs = CourseCatalog.ordered.to_a
      @course_counts = Segment.where(catalog_id: @catalogs.map(&:id), active: true).group(:catalog_id).count
    end

    def show
      @courses = @catalog.segments.where(active: true).includes(:sport).order(Arel.sql("LOWER(segments.name)"), :id)
      @efforts_count = SegmentEffort.where(segment_id: @catalog.segments.select(:id)).count
    end

    def new
      @catalog = CourseCatalog.new(source: "local")
    end

    def create
      @catalog = CourseCatalog.new(catalog_params.merge(source: "local", key: unique_key(catalog_params[:name])))
      if @catalog.save
        audit(:catalog_created, name: @catalog.name, platform: @catalog.platform)
        redirect_to admin_catalog_path(@catalog), notice: t("admin.catalogs.flash.created")
      else
        render :new, status: :unprocessable_content
      end
    end

    def edit; end

    def update
      if @catalog.update(catalog_params.except(:platform))
        audit(:catalog_updated, name: @catalog.name)
        redirect_to admin_catalog_path(@catalog), notice: t("admin.catalogs.flash.updated")
      else
        render :edit, status: :unprocessable_content
      end
    end

    def destroy
      courses = @catalog.segments.count
      efforts = SegmentEffort.where(segment_id: @catalog.segments.select(:id)).count
      Audit.record(actor: current_user, action: :catalog_deleted, subject: nil,
                   metadata: { "key" => @catalog.key, "name" => @catalog.name, "courses" => courses, "efforts" => efforts })
      @catalog.destroy!
      redirect_to admin_catalogs_path, notice: t("admin.catalogs.flash.deleted")
    end

    def enable
      @catalog.update!(active: true)
      Catalogs::BackfillJob.perform_later(@catalog)
      audit(:catalog_enabled)
      redirect_to admin_catalog_path(@catalog), notice: t("admin.catalogs.flash.enabled")
    end

    def disable
      @catalog.update!(active: false)
      audit(:catalog_disabled)
      redirect_to admin_catalog_path(@catalog), notice: t("admin.catalogs.flash.disabled")
    end

    private

    def set_catalog
      @catalog = CourseCatalog.find_by!(key: params[:key])
    end

    def require_local
      raise ActiveRecord::RecordNotFound unless @catalog.local?
    end

    def catalog_params
      params.fetch(:course_catalog, {}).permit(:name, :description, :attribution, :platform)
        .tap { |values| values[:platform] = values[:platform].presence if values.key?(:platform) }
    end

    # The key is derived once from the first name and never changes: renaming
    # a catalog keeps its URL and its identity.
    def unique_key(name)
      base = Allure::Catalogs::Course.key_for(name).tr("-", "_").first(32)
      base = "catalog" if base.blank? || base == "course"
      candidate = base
      suffix = 1
      while CourseCatalog.exists?(key: candidate)
        suffix += 1
        candidate = "#{base}_#{suffix}"
      end
      candidate
    end

    def audit(action, **metadata)
      Audit.record(actor: current_user, action:, subject: @catalog,
                   metadata: { "key" => @catalog.key }.merge(metadata.compact.transform_keys(&:to_s)))
    end
  end
end
