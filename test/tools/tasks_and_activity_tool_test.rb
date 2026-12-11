require "test_helper"

class TasksAndActivityToolTest < ActiveSupport::TestCase
  setup { @user = create(:user) }

  test "create defaults the assignee to the record's responsible" do
    owner = create(:user)
    customer = create(:customer, responsible_consultant: owner)
    result = call_tool(TasksTool, user: @user, operation: "create", linkable_type: "Customer", linkable_id: customer.id,
                       title: "Call back", due_date: Date.tomorrow.iso8601, confirm: true)
    assert_equal owner.id, result.dig("task", "assigned_to", "id")
    assert_equal "medium", result.dig("task", "priority")
  end

  test "create refuses past due dates and bad links" do
    customer = create(:customer)
    result = call_tool(TasksTool, user: @user, operation: "create", linkable_type: "Customer", linkable_id: customer.id,
                       title: "Late", due_date: Date.yesterday.iso8601, confirm: true)
    assert_match(/past/, result["errors"].join)

    result = call_tool(TasksTool, user: @user, operation: "create", linkable_type: "User", linkable_id: 1, title: "x", due_date: "2030-01-01")
    assert_includes result["errors"].first, "Prospect, Customer, Proposal"
  end

  test "overdue filter, mark_done, cancel and reassign" do
    task = create(:task, :overdue, assigned_to: @user)
    create(:task, assigned_to: @user)
    assert_equal [ task.id ], call_tool(TasksTool, user: @user, overdue: true)["tasks"].map { |t| t["id"] }

    call_tool(TasksTool, user: @user, operation: "mark_done", id: task.id, confirm: true)
    assert task.reload.done?

    other = create(:task)
    result = call_tool(TasksTool, user: @user, operation: "cancel", id: other.id, confirm: true)
    assert_equal "error", result["status"]
    call_tool(TasksTool, user: @user, operation: "cancel", id: other.id, cancellation_reason: "Not needed", confirm: true)
    assert other.reload.cancelled?

    third = create(:task)
    call_tool(TasksTool, user: @user, operation: "reassign", id: third.id, assigned_to_id: @user.id, confirm: true)
    assert_equal @user, third.reload.assigned_to
  end

  test "log_touchpoint is attributed to the caller and backdated" do
    proposal = create(:proposal, :sent)
    assert_no_difference -> { ActivityLog.count } do
      call_tool(ActivityTool, user: @user, operation: "log_touchpoint", loggable_type: "Proposal", loggable_id: proposal.id,
                touchpoint_type: "call", content: "Talked budget")
    end

    result = call_tool(ActivityTool, user: @user, operation: "log_touchpoint", loggable_type: "Proposal", loggable_id: proposal.id,
                       touchpoint_type: "call", content: "Talked budget", occurred_at: 2.days.ago.to_date.iso8601, confirm: true)
    assert_equal "saved", result["status"]
    entry = proposal.activity_logs.touchpoint.sole
    assert_equal @user, entry.user
    assert_equal 2.days.ago.to_date, proposal.reload.last_activity_date

    listed = call_tool(ActivityTool, user: @user, loggable_type: "Proposal", loggable_id: proposal.id, kind: "touchpoints")
    assert_equal [ "Talked budget" ], listed["activity"].map { |a| a["content"] }
  end

  test "log_touchpoint refuses unknown types" do
    customer = create(:customer)
    result = call_tool(ActivityTool, user: @user, operation: "log_touchpoint", loggable_type: "Customer", loggable_id: customer.id,
                       touchpoint_type: "fax", content: "x")
    assert_includes result["errors"].first, "call, email, meeting, other, chat"
  end
end
