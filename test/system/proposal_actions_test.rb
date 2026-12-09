require "application_system_test_case"

class ProposalActionsTest < ApplicationSystemTestCase
  setup do
    @user = create(:user)
    @customer = create(:customer, company_name: "Menu Co")
    sign_in_via_ui(@user)
  end

  test "close menu groups the outcomes" do
    proposal = create(:proposal, :sent, linkable: @customer, title: "Menu proposal")
    visit proposal_path(proposal)

    assert_no_button "Mark as Won"
    click_on "Close proposal"
    click_on "Mark as Won"
    within "#won-modal" do
      assert_text "Mark Proposal as Won"
    end
  end

  test "a draft is deleted from the more-actions menu" do
    draft = create(:proposal, linkable: @customer, title: "Draft by mistake")
    visit proposal_path(draft)

    find("button[aria-label='More actions']").click
    accept_confirm { click_on "Delete draft" }

    assert_text "Proposal was successfully deleted."
    assert_not Proposal.exists?(draft.id)
    visit customer_path(@customer)
    assert_text "Proposal deleted: Draft by mistake"
  end

  test "a sent proposal cannot be deleted" do
    sent = create(:proposal, :sent, linkable: @customer)
    visit proposal_path(sent)

    find("button[aria-label='More actions']").click
    assert_link "Duplicate"
    assert_no_button "Delete draft"
  end
end
