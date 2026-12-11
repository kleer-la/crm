require "test_helper"

class McpSuggestionTest < ActiveSupport::TestCase
  setup do
    @author = create(:user)
    @suggestion = McpSuggestion.create!(friction: "Could not find X", author: @author)
  end

  test "starts pending" do
    assert_equal "pending", @suggestion.status
  end

  test "triage out of pending needs a resolution and records who" do
    admin = create(:user, :admin)
    assert_raises(ActiveRecord::RecordInvalid) { @suggestion.triage!(status: "dismissed", resolution: "", by: admin) }

    @suggestion.triage!(status: "tracked", resolution: "Issue #60", by: admin)
    assert_equal admin, @suggestion.resolved_by
    assert @suggestion.resolved_at
  end

  test "back to pending reopens it" do
    admin = create(:user, :admin)
    @suggestion.triage!(status: "done", resolution: "Fixed", by: admin)
    @suggestion.triage!(status: "pending", resolution: nil, by: admin)
    assert_nil @suggestion.resolved_by
    assert_nil @suggestion.resolution
  end

  test "status must be known" do
    @suggestion.status = "weird"
    assert_not @suggestion.valid?
  end
end
