# Keep people signed in across browser restarts. Without expire_after the
# session cookie has no Expires and the browser drops it when it closes, so
# everyone had to sign in with Google again every day. The expiry slides: every
# request re-issues the cookie, so only 30 days without using the CRM log you
# out. Deactivation still takes effect on the next request
# (ApplicationController#require_active_role).
Rails.application.config.session_store :cookie_store, key: "_crm_session", expire_after: 30.days
