class Current < ActiveSupport::CurrentAttributes
  attribute :session
  # The browser asking, read by the security emails.
  attribute :user_agent
  # A REST API request authenticates with a token instead of a browser
  # session (docs/dev/API.md); it never has both.
  attribute :api_token

  def user = session ? session.user : api_token&.user
end
