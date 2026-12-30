# frozen_string_literal: true

module ApiTokens
  # Creating and revoking an API token (docs/dev/API.md). Both are security
  # changes, so both are mailed to the account.
  module Lifecycle
    module_function

    # Returns [token, secret]; the secret is never stored.
    def issue!(user:, name:, scopes:, expires_in_days:, mcp_geometry: "none")
      token, secret = ApiToken.issue!(user:, name:, scopes:, expires_in_days:, mcp_geometry:)
      Auth::SecurityNotice.deliver(user, "api_token_created", token_name: token.name,
                                                          mcp_geometry: token.mcp_geometry)
      [ token, secret ]
    end

    def revoke!(token, by:)
      return if token.revoked?

      token.revoke!(by:)
      details = { token_name: token.name }
      # The browser is the operator's, not the member's.
      details[:user_agent] = nil if by == "operator"
      Auth::SecurityNotice.deliver(token.user, "api_token_revoked", **details)
    end
  end
end
