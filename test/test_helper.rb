ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "support/mcp_test_helper"

module ActiveSupport
  class TestCase
    include FactoryBot::Syntax::Methods
    include McpTestHelper

    parallelize(workers: :number_of_processors)

    # Reset rate_limit counters so tests don't throttle each other.
    setup do
      ActionController::Base.cache_store.clear
      ActionController::API.cache_store.clear
    end
  end
end

module ActionDispatch
  class IntegrationTest
    include FactoryBot::Syntax::Methods
    include McpTestHelper

    def sign_in(user)
      OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
        provider: "google_oauth2",
        uid: user.google_uid,
        info: {
          email: user.email,
          name: user.name,
          image: user.avatar_url
        }
      )
      get "/auth/google_oauth2/callback"
    end
  end
end

OmniAuth.config.test_mode = true
