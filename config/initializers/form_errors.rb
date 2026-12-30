# frozen_string_literal: true

require_relative "../../lib/allure/form_errors"

Rails.application.config.action_view.field_error_proc = lambda do |html_tag, tag|
  Allure::FormErrors::Field.call(html_tag, tag)
end

ActionView::Helpers::ActiveModelInstanceTag.prepend(Allure::FormErrors::Tag)
