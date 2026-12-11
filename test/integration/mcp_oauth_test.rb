require "test_helper"

# OAuth 2.1 for MCP clients: metadata -> dynamic registration -> authorization
# behind the Google login -> token with PKCE -> use -> refresh.
class McpOauthTest < ActionDispatch::IntegrationTest
  REDIRECT_URI = "https://claude.ai/api/mcp/auth_callback".freeze

  setup do
    @user = create(:user, name: "Ana Consultora")
    @verifier = SecureRandom.urlsafe_base64(48)
    @challenge = Base64.urlsafe_encode64(OpenSSL::Digest::SHA256.digest(@verifier), padding: false)
  end

  test "publishes both discovery documents" do
    get "/.well-known/oauth-authorization-server"
    body = response.parsed_body
    assert_equal "http://www.example.com/oauth/authorize", body["authorization_endpoint"]
    assert_equal "http://www.example.com/oauth/register", body["registration_endpoint"]
    assert_equal [ "S256" ], body["code_challenge_methods_supported"]
    assert_equal [ "none" ], body["token_endpoint_auth_methods_supported"]

    get "/.well-known/oauth-protected-resource"
    assert_equal "http://www.example.com/mcp", response.parsed_body["resource"]
    assert_equal [ "http://www.example.com" ], response.parsed_body["authorization_servers"]
  end

  test "registration cleans the client name and requires redirect uris" do
    post "/oauth/register", params: { client_name: "Claude\nApprove now!#{'x' * 80}", redirect_uris: [ REDIRECT_URI ] }, as: :json
    assert_response :created
    assert_equal 60, response.parsed_body["client_name"].length
    assert_no_match(/\n/, response.parsed_body["client_name"])
    assert_equal "none", response.parsed_body["token_endpoint_auth_method"]

    post "/oauth/register", params: { client_name: "No uris" }, as: :json
    assert_response :bad_request
  end

  test "full flow: login resumes the consent screen, the token identifies the user, refresh rotates" do
    client = register_client
    authorize_params = { client_id: client["client_id"], redirect_uri: REDIRECT_URI, response_type: "code",
                         scope: "mcp", state: "xyz", code_challenge: @challenge, code_challenge_method: "S256" }

    get "/oauth/authorize", params: authorize_params
    assert_redirected_to login_path

    sign_in @user
    location = URI(response.location)
    assert_equal "/oauth/authorize", location.path
    assert_equal authorize_params.stringify_keys, Rack::Utils.parse_query(location.query)
    follow_redirect!
    assert_response :success
    assert_includes response.body, "Claude"
    assert_includes response.body, "Ana Consultora"

    post "/oauth/authorize", params: authorize_params
    query = Rack::Utils.parse_query(URI(response.headers["Location"]).query)
    assert_equal "xyz", query["state"]

    tokens = exchange(grant_type: "authorization_code", code: query["code"], redirect_uri: REDIRECT_URI,
                      client_id: client["client_id"], code_verifier: @verifier)
    assert_equal "mcp", tokens["scope"]
    assert_equal 1.day.to_i, tokens["expires_in"]
    assert_equal @user, OauthAccess.authenticate(tokens["access_token"])

    refreshed = exchange(grant_type: "refresh_token", refresh_token: tokens["refresh_token"], client_id: client["client_id"])
    assert_equal @user, OauthAccess.authenticate(refreshed["access_token"])

    post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: tokens["refresh_token"], client_id: client["client_id"] }
    assert_response :bad_request, "the previous refresh token is revoked once the new access token is used"
  end

  test "a wrong code verifier gets no token" do
    client = register_client
    sign_in @user
    post "/oauth/authorize", params: { client_id: client["client_id"], redirect_uri: REDIRECT_URI, response_type: "code",
                                       scope: "mcp", code_challenge: @challenge, code_challenge_method: "S256" }
    code = Rack::Utils.parse_query(URI(response.headers["Location"]).query)["code"]

    post "/oauth/token", params: { grant_type: "authorization_code", code: code, redirect_uri: REDIRECT_URI,
                                   client_id: client["client_id"], code_verifier: "not-the-verifier" }
    assert_response :bad_request
  end

  test "pending users cannot reach the consent screen" do
    client = register_client
    pending = create(:user, :pending)
    sign_in pending
    get "/oauth/authorize", params: { client_id: client["client_id"], redirect_uri: REDIRECT_URI, response_type: "code",
                                      scope: "mcp", code_challenge: @challenge, code_challenge_method: "S256" }
    assert_redirected_to pending_approval_path
  end

  test "tokens of deactivated users stop working" do
    token = mcp_token_for(@user)
    assert OauthAccess.valid?(token)

    @user.update!(active: false)
    assert_not OauthAccess.valid?(token)
  end

  test "expired, revoked and foreign-scope tokens are not valid" do
    assert_not OauthAccess.valid?(nil)
    assert_not OauthAccess.valid?("made-up")
    assert_not OauthAccess.valid?(mcp_token_for(@user, scopes: "other"))

    token = mcp_token_for(@user)
    Doorkeeper::AccessToken.by_token(token).revoke
    assert_not OauthAccess.valid?(token)

    expired = mcp_token_for(@user, expires_in: 1.minute)
    travel 2.minutes do
      assert_not OauthAccess.valid?(expired)
    end
  end

  private

  def register_client
    post "/oauth/register", params: { client_name: "Claude", redirect_uris: [ REDIRECT_URI ] }, as: :json
    response.parsed_body
  end

  def exchange(**params)
    post "/oauth/token", params: params
    assert_response :success
    response.parsed_body
  end
end
