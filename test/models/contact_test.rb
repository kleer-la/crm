require "test_helper"

class ContactTest < ActiveSupport::TestCase
  test "valid contact" do
    contact = build(:contact)
    assert contact.valid?
  end

  test "requires name" do
    contact = build(:contact, name: nil)
    assert_not contact.valid?
    assert_includes contact.errors[:name], "can't be blank"
  end

  test "requires email" do
    contact = build(:contact, email: nil)
    assert_not contact.valid?
    assert_includes contact.errors[:email], "can't be blank"
  end

  test "belongs to customer" do
    customer = create(:customer)
    contact = create(:contact, customer: customer)
    assert_equal customer, contact.customer
  end

  test "marking a contact primary demotes the customer's other contacts" do
    customer = create(:customer)
    first = create(:contact, customer: customer, primary: true)
    second = create(:contact, customer: customer, primary: false)
    second.update!(primary: true)
    assert_not first.reload.primary?
  end

  test "remove! refuses the last contact and promotes another when removing the primary" do
    customer = create(:customer)
    primary = create(:contact, customer: customer, primary: true)
    assert_raises(Contact::LastContactError) { primary.remove! }

    other = create(:contact, customer: customer, primary: false)
    primary.remove!
    assert other.reload.primary?
  end
end
