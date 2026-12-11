class Contact < ApplicationRecord
  class LastContactError < StandardError; end

  belongs_to :customer

  validates :name, presence: true
  validates :email, presence: true

  # One primary per customer: marking a contact primary demotes the others.
  after_save :demote_other_primaries, if: -> { primary? && saved_change_to_primary? }

  # A customer keeps at least one contact; removing the primary one promotes the
  # oldest remaining contact.
  def remove!
    raise LastContactError, "Cannot remove the last contact." if customer.contacts.count <= 1

    transaction do
      destroy!
      customer.contacts.order(:created_at).first.update!(primary: true) if primary?
    end
  end

  private

  def demote_other_primaries
    customer.contacts.where.not(id: id).update_all(primary: false)
  end
end
