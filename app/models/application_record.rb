class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # Numericality supplies the range as `count`; format its bounds only when the
  # error is read so the member's current locale controls the thousands separator.
  def self.range_error_message(attribute, range)
    key = "activerecord.errors.models.#{model_name.i18n_key}.attributes.#{attribute}.range"

    lambda do |_record, _options|
      I18n.t(key,
             min: ActiveSupport::NumberHelper.number_to_delimited(range.begin),
             max: ActiveSupport::NumberHelper.number_to_delimited(range.end))
    end
  end
end
