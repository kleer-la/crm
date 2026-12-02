require "application_system_test_case"

class ConversationLinkSearchTest < ApplicationSystemTestCase
  setup do
    @user = create(:user)
    @conversation = create(:conversation, :with_messages)
    create(:customer, company_name: "Acme Corp")
    create(:prospect, company_name: "Acme Labs")
    create(:customer, company_name: "Globex")
    sign_in_via_ui(@user)
  end

  test "typing part of a name finds the company and clicking it links the conversation" do
    visit conversation_path(@conversation)

    fill_in "Link to", with: "acme"
    within("#linkable_results") do
      assert_button "Acme Corp"
      assert_button "Acme Labs"
      assert_no_button "Globex"
      click_on "Acme Labs"
    end

    assert_text "Linked to Acme Labs"
    assert_equal "Prospect", @conversation.reload.linkable_type
  end

  test "escape closes the results" do
    visit conversation_path(@conversation)

    fill_in "Link to", with: "acme"
    assert_selector "#linkable_results", text: "Acme Corp"
    find_field("Link to").send_keys(:escape)
    assert_no_selector "#linkable_results", text: "Acme Corp", visible: :visible
  end
end
