# frozen_string_literal: true

# The one-time guided-setup offer (docs/dev/SETUP.md §2). Including this concern
# in ApplicationController makes the macro available to every controller; the
# development impersonation module is included afterwards and can override the
# suppression hook through `super`.
module GuidedSetupPrompt
  extend ActiveSupport::Concern

  class_methods do
    def prompts_guided_setup(only:)
      before_action :offer_guided_setup, only:
    end
  end

  private

  def offer_guided_setup
    return unless guided_setup_prompt_eligible?

    now = Time.current
    stamped = User.where(id: current_user.id, setup_prompted_at: nil)
      .update_all(setup_prompted_at: now, updated_at: now) == 1
    return unless stamped

    flash.keep
    redirect_to setup_path
  end

  def guided_setup_prompt_eligible?
    request.get? && request.format.html? &&
      request.headers["Turbo-Frame"].nil? &&
      !guided_setup_prefetch? && !request.xhr? &&
      current_user.present? && current_user.setup_prompted_at.nil? &&
      !Allure::Demo.shared_account?(current_user) && !guided_setup_prompt_suppressed?
  end

  def guided_setup_prefetch?
    %w[X-Sec-Purpose Sec-Purpose Purpose].any? do |header|
      request.headers[header].to_s.downcase.include?("prefetch")
    end
  end

  # Development impersonation overrides this hook while it acts as another
  # account, so looking at a landing page never consumes that account's offer.
  def guided_setup_prompt_suppressed? = false
end
