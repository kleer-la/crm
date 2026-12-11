# OAuth 2.1 authorization server for the MCP endpoint (/mcp), configured like
# Keventer and Fugazzeta. Claude clients register themselves (DCR, see
# Oauth::RegistrationsController) as public clients and authorize with PKCE on
# behalf of the CRM user signed in with Google.
Doorkeeper.configure do
  orm :active_record

  # The consent screen is an ordinary page of the app: same layout, and the
  # same login and active-role filters as everything else.
  base_controller "ApplicationController"

  # ApplicationController's filters already sent anyone signed out, pending or
  # deactivated to the login page (which brings them back here afterwards), so
  # by now current_user is an active consultant or admin.
  resource_owner_authenticator do
    current_user || redirect_to(login_path)
  end

  grant_flows %w[authorization_code refresh_token]
  force_pkce
  force_ssl_in_redirect_uri { |uri| %w[localhost 127.0.0.1].exclude?(uri.host) }
  allow_token_introspection false

  # One day, as in Keventer (#242): with refresh tokens the client renews it
  # silently, and nobody is asked to log in again every couple of hours.
  access_token_expires_in 1.day
  use_refresh_token
  revoke_previous_authorization_code_token

  hash_token_secrets
  hash_application_secrets

  default_scopes :mcp
  enforce_configured_scopes

  # The consent screen is always shown: a client registers itself, so its
  # name is the only thing telling the user what they are letting in.
  skip_authorization { false }
end

Rails.application.config.to_prepare do
  Doorkeeper::AuthorizationsController.layout "application"
  Doorkeeper::TokensController.rate_limit(**RequestRateLimit::OAUTH_TOKEN,
    with: -> { render json: { error: "rate_limited" }, status: :too_many_requests })
end
