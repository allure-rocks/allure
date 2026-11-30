# frozen_string_literal: true

# An instance catalog of reference courses (docs/dev/CATALOGS.md). It owns its
# courses instead of a member; only an active catalog is listed and matched,
# and only against the activities of its practice place.
class CourseCatalog < ApplicationRecord
  SOURCES = %w[local bundled].freeze
  KEY_FORMAT = /\A[a-z0-9_]{1,40}\z/

  has_many :segments, foreign_key: :catalog_id, inverse_of: :catalog, dependent: :destroy

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(Arel.sql("LOWER(name)"), :id) }

  normalizes :name, :description, :attribution, :license, :source_url, with: ->(value) { value.to_s.strip.presence }

  validates :key, presence: true, uniqueness: true, format: { with: KEY_FORMAT }
  validates :name, presence: true, length: { maximum: 120 }
  validates :description, length: { maximum: 2_000 }, allow_nil: true
  validates :source, inclusion: { in: SOURCES }
  validates :platform, inclusion: { in: ->(_) { Allure::Virtual::Platforms.all.map(&:key) } }, allow_nil: true
  validates :attribution, length: { maximum: 200 }, allow_nil: true
  validates :license, length: { maximum: 120 }, allow_nil: true
  validates :source_url, format: { with: %r{\Ahttps?://\S+\z} }, allow_nil: true
  validates :active, inclusion: { in: [ true, false ] }

  def local? = source == "local"
  def bundled? = source == "bundled"
  def virtual? = platform.present?

  # The practice place this catalog applies to: `:real`, or a platform key
  # (Allure::Catalogs::PracticePlace).
  def practice_place = platform.presence || Allure::Catalogs::PracticePlace::REAL

  def platform_entry = (Allure::Virtual::Platforms.fetch(platform) if platform)

  def to_param = key
end
