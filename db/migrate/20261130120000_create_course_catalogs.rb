# frozen_string_literal: true

# docs/dev/CATALOGS.md: an instance catalog owns reference courses instead of a
# member. A course has exactly one owner, a member or a catalog, and a catalog
# course is always readable by the instance's members.
class CreateCourseCatalogs < ActiveRecord::Migration[8.1]
  def change
    create_table :course_catalogs do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.text :description
      t.string :source, null: false
      t.string :platform
      t.string :attribution
      t.string :license
      t.string :source_url
      t.string :data_version
      t.boolean :active, null: false, default: false
      t.timestamps

      t.index :key, unique: true
      t.check_constraint "key ~ '^[a-z0-9_]{1,40}$'", name: "course_catalogs_key"
      t.check_constraint "char_length(name) BETWEEN 1 AND 120", name: "course_catalogs_name_length"
      t.check_constraint "description IS NULL OR char_length(description) <= 2000",
                         name: "course_catalogs_description_length"
      t.check_constraint "source IN ('local', 'bundled')", name: "course_catalogs_source"
      t.check_constraint "attribution IS NULL OR char_length(attribution) <= 200",
                         name: "course_catalogs_attribution_length"
      t.check_constraint "license IS NULL OR char_length(license) <= 120", name: "course_catalogs_license_length"
      t.check_constraint "source_url IS NULL OR source_url ~ '^https?://'", name: "course_catalogs_source_url"
    end

    change_column_null :segments, :user_id, true
    add_reference :segments, :catalog, foreign_key: { to_table: :course_catalogs, on_delete: :cascade }, index: false
    add_column :segments, :catalog_key, :string
    add_column :segments, :catalog_digest, :string

    add_index :segments, %i[catalog_id catalog_key], unique: true,
                                                    where: "active AND catalog_id IS NOT NULL",
                                                    name: "index_segments_on_live_catalog_key"
    add_index :segments, :catalog_id, where: "catalog_id IS NOT NULL"
    add_check_constraint :segments, "(user_id IS NULL) <> (catalog_id IS NULL)", name: "segments_single_owner"
    add_check_constraint :segments,
                         "(catalog_id IS NULL) = (catalog_key IS NULL) AND (catalog_id IS NULL) = (catalog_digest IS NULL)",
                         name: "segments_catalog_identity"
    add_check_constraint :segments, "catalog_key IS NULL OR char_length(catalog_key) BETWEEN 1 AND 120",
                         name: "segments_catalog_key_length"
    add_check_constraint :segments, "catalog_id IS NULL OR visibility = 'public'", name: "segments_catalog_public"
  end
end
