# frozen_string_literal: true

module Allure
  # About two hundred call sites pass a plain count:. Format it at the final
  # interpolation, after pluralization, rather than changing each caller or the
  # value they keep; merge keeps the caller's hash untouched.
  module DelimitedCounts
    def interpolate(locale, subject, values = {})
      count = values[:count]
      return super unless count.is_a?(Integer) && count.abs >= 1_000

      delimiter = I18n.t("number.format.delimiter", locale:)
      values = values.merge(count: ActiveSupport::NumberHelper.number_to_delimited(count, delimiter:))
      super(locale, subject, values)
    end
  end
end

I18n::Backend::Simple.prepend(Allure::DelimitedCounts)

Rails.application.configure do
  config.i18n.available_locales = %i[fr en de es nl]
  config.i18n.default_locale = :fr

  # A missing translation should be loud in development and test, and quiet in
  # production — where falling back to English beats rendering an error.
  config.i18n.fallbacks = [ :en ]
  config.i18n.raise_on_missing_translations = !Rails.env.production?
end
