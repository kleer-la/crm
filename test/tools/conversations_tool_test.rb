require "test_helper"

class ConversationsToolTest < ActiveSupport::TestCase
  setup { @user = create(:user) }

  test "list shows only open Instagram conversations by default, most recent first" do
    older = create(:conversation, :instagram, contact_name: "Ana", last_message_at: 2.days.ago)
    newer = create(:conversation, :instagram, contact_name: "Beto", last_message_at: 1.hour.ago)
    create(:conversation, :instagram, :closed)
    create(:conversation, contact_name: "WhatsApp contact")

    result = call_tool(ConversationsTool, user: @user)
    assert_equal [ newer.id, older.id ], result["conversations"].map { |c| c["id"] }
    assert_equal 2, result["total"]
    assert_equal "instagram", result["conversations"].first["platform"]

    assert_equal 3, call_tool(ConversationsTool, user: @user, status: "all")["total"]
  end

  test "list filters by name, linked record and assignee" do
    prospect = create(:prospect)
    linked = create(:conversation, :instagram, contact_name: "Carla Gómez", linkable: prospect, assigned_user: @user)
    create(:conversation, :instagram, contact_name: "Diego")

    assert_equal [ linked.id ], call_tool(ConversationsTool, user: @user, q: "carla")["conversations"].map { |c| c["id"] }
    result = call_tool(ConversationsTool, user: @user, linkable_type: "Prospect", linkable_id: prospect.id)
    assert_equal [ linked.id ], result["conversations"].map { |c| c["id"] }
    assert_equal({ "type" => "Prospect", "id" => prospect.id, "name" => prospect.company_name }, result["conversations"].first["linked_to"])
    assert_equal [ linked.id ], call_tool(ConversationsTool, user: @user, assigned_to_id: @user.id)["conversations"].map { |c| c["id"] }

    assert_equal "error", call_tool(ConversationsTool, user: @user, status: "archived")["status"]
  end

  test "get returns the last messages oldest first, with paging" do
    conversation = create(:conversation, :instagram)
    first = create(:message, conversation: conversation, content: "Hola", sent_at: 3.hours.ago)
    create(:message, :outbound, conversation: conversation, user: @user, content: "¿En qué te ayudo?", sent_at: 2.hours.ago)
    create(:message, conversation: conversation, content: "Un curso", sent_at: 1.hour.ago)

    result = call_tool(ConversationsTool, user: @user, operation: "get", id: conversation.id)
    assert_equal [ "Hola", "¿En qué te ayudo?", "Un curso" ], result["messages"].map { |m| m["content"] }
    assert_equal [ "contact", @user.display_name, "contact" ], result["messages"].map { |m| m["from"] }
    assert_equal false, result["older_messages"]

    page = call_tool(ConversationsTool, user: @user, operation: "get", id: conversation.id, limit: 2)
    assert_equal true, page["older_messages"]
    earlier = call_tool(ConversationsTool, user: @user, operation: "get", id: conversation.id,
                        before: page["messages"].first["sent_at"])
    assert_equal [ first.id ], earlier["messages"].map { |m| m["id"] }
  end

  test "get does not mark the conversation as read" do
    conversation = create(:conversation, :instagram, :with_messages)
    assert_no_difference "ConversationReadState.count" do
      call_tool(ConversationsTool, user: @user, operation: "get", id: conversation.id)
    end
  end

  test "WhatsApp conversations are not reachable" do
    whatsapp = create(:conversation, :with_messages)
    result = call_tool(ConversationsTool, user: @user, operation: "get", id: whatsapp.id)
    assert_equal [ "No conversation with id #{whatsapp.id}" ], result["errors"]
  end

  test "it is read-only" do
    assert_equal true, ConversationsTool.annotations[:read_only_hint]
    assert_not_includes ConversationsTool.input_schema.key_map.map(&:name), "confirm"
  end
end
