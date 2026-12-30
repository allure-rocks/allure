# frozen_string_literal: true

module Auth
  # Mails a security change to the account it touches (docs/dev/AUTH.md §7),
  # with when it was made and from which browser. Both are read here, at the
  # change: the mail is written later, by a job that knows neither.
  module SecurityNotice
    module_function

    def deliver(user, event, user_agent: Current.user_agent, **details)
      SecurityMailer.notice(user, event, at: Time.current, device: Allure::UserAgent.label(user_agent), **details).deliver_later
    end
  end
end
