require "application_system_test_case"

class ProposalDuplicateTest < ApplicationSystemTestCase
  setup do
    @user = create(:user)
    customer = create(:customer, company_name: "Dup Co")
    @source = create(:proposal, linkable: customer, title: "Workshop Dup Co", description: "Two days")
    sign_in_via_ui(@user)
  end

  test "cancelling a duplicate leaves no new proposal" do
    visit proposal_path(@source)

    assert_no_difference "Proposal.count" do
      find("button[aria-label='More actions']").click
      click_on "Duplicate"
      assert_text "Nothing is saved until you click Create"
      assert_field "Title", with: "Workshop Dup Co"
      click_on "Cancel"
      assert_current_path proposal_path(@source)
    end
  end

  test "saving a duplicate creates a draft owned by the current user" do
    visit proposal_path(@source)
    find("button[aria-label='More actions']").click
    click_on "Duplicate"
    fill_in "Title", with: "Workshop Dup Co — 2nd edition"
    click_on "Create Proposal"

    assert_text "Proposal was successfully created."
    assert_text "Duplicated from proposal: Workshop Dup Co"
    copy = Proposal.find_by!(title: "Workshop Dup Co — 2nd edition")
    assert_equal @user, copy.responsible_consultant
    assert_equal "draft", copy.status
  end
end
