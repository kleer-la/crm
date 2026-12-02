require "application_system_test_case"

class ProposalClientContextTest < ApplicationSystemTestCase
  setup do
    @user = create(:user)
    @acme = create(:customer, company_name: "Acme Corp")
    @globex = create(:customer, company_name: "Globex")
    create(:proposal, linkable: @acme, responsible_consultant: @user, status: :sent, title: "Acme training", estimated_value: 3_000)
    sign_in_via_ui(@user)
  end

  test "choosing a company loads its context, switching type clears it" do
    visit new_proposal_path
    assert_no_text "Context for"

    select "Customer", from: "proposal[linkable_type]"
    select "Acme Corp", from: "proposal[linkable_id]"
    within("#client_context") do
      assert_text "Context for Acme Corp"
      assert_text "Acme training"
    end

    select "Globex", from: "proposal[linkable_id]"
    within("#client_context") do
      assert_text "Context for Globex"
      assert_text "No other proposals for this client."
      assert_no_text "Acme training"
    end

    select "Prospect", from: "proposal[linkable_type]"
    assert_no_text "Context for"
  end
end
