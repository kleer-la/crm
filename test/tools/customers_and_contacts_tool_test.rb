require "test_helper"

class CustomersAndContactsToolTest < ActiveSupport::TestCase
  setup { @user = create(:user) }

  test "customers create needs a first contact" do
    result = call_tool(CustomersTool, user: @user, operation: "create", company_name: "Globex")
    assert_includes result["errors"].first, "contact_name"

    result = call_tool(CustomersTool, user: @user, operation: "create", company_name: "Globex",
                       contact_name: "Hank", contact_email: "hank@globex.com", confirm: true)
    assert_equal "saved", result["status"]
    customer = Customer.find_by!(company_name: "Globex")
    assert customer.contacts.sole.primary?
  end

  test "customers get and update" do
    customer = create(:customer, :with_contact)
    result = call_tool(CustomersTool, user: @user, operation: "get", id: customer.id)
    assert_equal 1, result["contacts"].size

    result = call_tool(CustomersTool, user: @user, operation: "update", id: customer.id, status: "at_risk", confirm: true)
    assert_equal [ "active", "at_risk" ], result.dig("changes", "status")

    result = call_tool(CustomersTool, user: @user, operation: "update", id: customer.id, status: "lost")
    assert_includes result["errors"].first, "active, inactive, at_risk"
  end

  test "contacts: marking one primary moves the flag" do
    customer = create(:customer, :with_contact)
    first = customer.contacts.sole
    call_tool(ContactsTool, user: @user, operation: "create", customer_id: customer.id, name: "New", email: "new@x.com",
              primary: true, confirm: true)
    assert_not first.reload.primary?
  end

  test "contacts: the last one cannot be deleted" do
    customer = create(:customer, :with_contact)
    result = call_tool(ContactsTool, user: @user, operation: "delete", id: customer.contacts.sole.id, confirm: true)
    assert_includes result["errors"].first, "last contact"
  end

  test "contacts: deleting the primary promotes another" do
    customer = create(:customer, :with_contact)
    primary = customer.contacts.sole
    other = create(:contact, customer: customer, primary: false)

    result = call_tool(ContactsTool, user: @user, operation: "delete", id: primary.id)
    assert_equal "preview", result["status"]
    assert Contact.exists?(primary.id)

    call_tool(ContactsTool, user: @user, operation: "delete", id: primary.id, confirm: true)
    assert_not Contact.exists?(primary.id)
    assert other.reload.primary?
  end
end
