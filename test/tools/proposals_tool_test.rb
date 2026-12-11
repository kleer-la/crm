require "test_helper"

class ProposalsToolTest < ActiveSupport::TestCase
  setup { @user = create(:user) }

  test "list shows open proposals by default" do
    create(:proposal, title: "Open one")
    create(:proposal, :won, title: "Won one")
    result = call_tool(ProposalsTool, user: @user)
    assert_equal [ "Open one" ], result["proposals"].map { |p| p["title"] }
    assert_nil result["proposals"].first["description"], "lists leave long texts out"
  end

  test "list by client" do
    customer = create(:customer)
    create(:proposal, linkable: customer, title: "Theirs")
    create(:proposal, title: "Someone else's")
    result = call_tool(ProposalsTool, user: @user, linkable_type: "Customer", linkable_id: customer.id)
    assert_equal [ "Theirs" ], result["proposals"].map { |p| p["title"] }
  end

  test "create on a converted prospect points to the customer" do
    prospect = create(:prospect, :converted)
    result = call_tool(ProposalsTool, user: @user, operation: "create", linkable_type: "Prospect", linkable_id: prospect.id,
                       title: "T", description: "D")
    assert_includes result["errors"].first, "customer #{prospect.converted_customer_id}"
  end

  test "create previews then saves as draft owned by the caller" do
    customer = create(:customer)
    args = { operation: "create", linkable_type: "Customer", linkable_id: customer.id, title: "Training", description: "Two days",
             estimated_value: 9_500.5, expected_close_date: "2027-02-01" }
    assert_no_difference -> { Proposal.count } do
      assert_equal "preview", call_tool(ProposalsTool, user: @user, **args)["status"]
    end
    result = call_tool(ProposalsTool, user: @user, **args, confirm: true)
    assert_equal "draft", result.dig("proposal", "status")
    assert_equal "9500.50", result.dig("proposal", "estimated_value")
    assert_equal "2027-02-01", result.dig("proposal", "expected_close_date")
    assert_equal({ "type" => "Customer", "id" => customer.id, "name" => customer.company_name }, result.dig("proposal", "client"))
  end

  test "bad dates are refused" do
    proposal = create(:proposal)
    result = call_tool(ProposalsTool, user: @user, operation: "update", id: proposal.id, expected_close_date: "next week")
    assert_includes result["errors"].first, "YYYY-MM-DD"
  end

  test "replacements edit the description in place" do
    proposal = create(:proposal, description: "Scope: two workshops. Price includes travel.")
    result = call_tool(ProposalsTool, user: @user, operation: "update", id: proposal.id, confirm: true,
                       replacements: [ { field: "description", find: "two workshops", replace: "three workshops" } ])
    assert_equal "saved", result["status"]
    assert_equal "Scope: three workshops. Price includes travel.", proposal.reload.description

    result = call_tool(ProposalsTool, user: @user, operation: "update", id: proposal.id,
                       replacements: [ { field: "description", find: "not there", replace: "x" } ])
    assert_includes result["errors"].first, "No match"
  end

  test "clear empties optional fields" do
    proposal = create(:proposal, notes: "old")
    call_tool(ProposalsTool, user: @user, operation: "update", id: proposal.id, clear: [ "notes" ], confirm: true)
    assert_nil proposal.reload.notes

    result = call_tool(ProposalsTool, user: @user, operation: "update", id: proposal.id, clear: [ "title" ])
    assert_includes result["errors"].first, "cannot empty title"
  end

  test "update cannot close a proposal" do
    proposal = create(:proposal, :sent)
    result = call_tool(ProposalsTool, user: @user, operation: "update", id: proposal.id, status: "won")
    assert_includes result["errors"].first, "mark_won"
  end

  test "mark_won requires a reason and recalculates revenue" do
    customer = create(:customer)
    proposal = create(:proposal, :sent, linkable: customer, estimated_value: 1000)

    result = call_tool(ProposalsTool, user: @user, operation: "mark_won", id: proposal.id, confirm: true)
    assert_equal "error", result["status"]

    call_tool(ProposalsTool, user: @user, operation: "mark_won", id: proposal.id, win_loss_reason: "Great fit", confirm: true)
    assert proposal.reload.won?
    assert_equal 1000, customer.reload.total_revenue
  end

  test "mark_no_response on a closed proposal is refused" do
    proposal = create(:proposal, :lost)
    result = call_tool(ProposalsTool, user: @user, operation: "mark_no_response", id: proposal.id)
    assert_includes result["errors"].first, "already closed"
  end

  test "claim takes an inbound lead and its prospect" do
    intake = create(:user, email: User::INTAKE_EMAIL, name: "Intake")
    prospect = create(:prospect, responsible_consultant: intake)
    proposal = create(:proposal, linkable: prospect, responsible_consultant: intake)

    call_tool(ProposalsTool, user: @user, operation: "claim", id: proposal.id, confirm: true)
    assert_equal @user, proposal.reload.responsible_consultant
    assert_equal @user, prospect.reload.responsible_consultant

    result = call_tool(ProposalsTool, user: @user, operation: "claim", id: proposal.id)
    assert_includes result["errors"].first, "not an unclaimed inbound lead"
  end

  test "only drafts can be deleted" do
    sent = create(:proposal, :sent)
    result = call_tool(ProposalsTool, user: @user, operation: "delete", id: sent.id, confirm: true)
    assert_includes result["errors"].first, "Only drafts"

    draft = create(:proposal)
    result = call_tool(ProposalsTool, user: @user, operation: "delete", id: draft.id, confirm: true)
    assert_equal draft.title, result.dig("deleted", "title")
    assert_not Proposal.exists?(draft.id)
  end

  test "previews leave no activity behind" do
    proposal = create(:proposal, :sent)
    assert_no_difference -> { ActivityLog.count } do
      call_tool(ProposalsTool, user: @user, operation: "mark_lost", id: proposal.id, win_loss_reason: "Price")
    end
    assert proposal.reload.sent?
  end

  test "confirmed writes log their activity" do
    proposal = create(:proposal, :sent)
    call_tool(ProposalsTool, user: @user, operation: "mark_lost", id: proposal.id, win_loss_reason: "Price", confirm: true)
    assert_includes proposal.activity_logs.pluck(:content), "Status changed from sent to lost"
  end
end
