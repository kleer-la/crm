require "application_system_test_case"

class ProposalFromConversationTest < ApplicationSystemTestCase
  setup do
    @user = create(:user)
    @conversation = create(:conversation, :with_messages, contact_name: "Laura Gomez", external_contact_id: "5491155501004")
    sign_in_via_ui(@user)
  end

  test "unlinked conversation: create the prospect, then the proposal" do
    visit conversation_path(@conversation)
    click_on "New proposal"

    assert_field "Primary contact name", with: "Laura Gomez"
    assert_field "Primary contact phone", with: "+5491155501004"
    fill_in "Company name", with: "Chat Co"
    fill_in "Primary contact email", with: "laura@chat.co"
    click_on "Create Prospect"

    assert_text "Prospect created and linked to the conversation"
    assert_select "proposal[linkable_id]", selected: "Chat Co"
    fill_in "Title", with: "Workshop for Chat Co"
    fill_in "proposal[description]", with: "Asked on WhatsApp"
    click_on "Create Proposal"

    assert_text "Proposal was successfully created."
    assert_text "Created from Whatsapp conversation with Laura Gomez"
    assert_equal "Chat Co", @conversation.reload.linkable.company_name
  end

  test "linked conversation goes straight to the proposal form" do
    customer = create(:customer, company_name: "Acme Corp")
    @conversation.update!(linkable: customer)

    visit conversation_path(@conversation)
    click_on "New proposal"

    assert_text "New proposal"
    assert_select "proposal[linkable_id]", selected: "Acme Corp"
  end
end
