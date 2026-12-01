# frozen_string_literal: true

module Catalogs
  # Installs the bundled catalogs (docs/dev/CATALOGS.md §7), from `db:seed` in
  # every environment: a missing catalog is created disabled, and a catalog
  # whose pinned data version changed has its courses applied — courses the
  # release no longer carries are archived. The operator's on/off choice is
  # never changed. A re-run with the same data writes nothing.
  class BundledInstaller
    def initialize(definitions: Allure::Catalogs::Bundled.all, logger: Rails.logger)
      @definitions = definitions
      @logger = logger
    end

    def call
      @definitions.map { |definition| install(definition) }
    end

    private

    def install(definition)
      catalog = CourseCatalog.find_or_initialize_by(key: definition.key)
      catalog.assign_attributes(
        source: "bundled", name: definition.name, description: definition.description,
        platform: definition.platform, attribution: definition.attribution, license: definition.license,
        source_url: definition.source_url
      )
      return catalog.tap { catalog.save! if catalog.changed? } if catalog.persisted? && catalog.data_version == definition.data_version

      catalog.save!
      result = Catalogs::Apply.new(catalog:, courses: definition.courses, archive_missing: true).call
      catalog.update!(data_version: definition.data_version)
      @logger.info(
        "[catalogs] #{definition.key} #{definition.data_version}: #{result.created} created, " \
        "#{result.updated} updated, #{result.replaced} replaced, #{result.archived} archived"
      )
      catalog
    end
  end
end
