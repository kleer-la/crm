class Conversation < ApplicationRecord
  include PgSearch::Model

  pg_search_scope :search_by_contact, against: :contact_name, using: { trigram: { threshold: 0.3 } }

  has_many :messages, dependent: :destroy
  has_many :proposals, dependent: :nullify
  has_many :read_states, class_name: "ConversationReadState", dependent: :destroy
  belongs_to :assigned_user, class_name: "User", optional: true
  belongs_to :linkable, polymorphic: true, optional: true

  enum :platform, { whatsapp: 0, instagram: 1, facebook: 2 }
  enum :status, { open: 0, closed: 1 }

  validates :platform, presence: true
  validates :external_contact_id, presence: true, uniqueness: { scope: :platform }
  validates :status, presence: true
  validates :linkable_type, inclusion: { in: %w[Customer Prospect] }, allow_blank: true

  scope :recent, -> { order(last_message_at: :desc) }

  # The company a new proposal from this conversation should belong to. Converting a
  # prospect does not relink its conversations, so follow it to the customer.
  def proposal_linkable
    return linkable.converted_customer if linkable.is_a?(Prospect) && linkable.converted?
    linkable
  end

  # Prefill for a prospect created from this conversation. Only WhatsApp ids are phone numbers.
  def prospect_prefill
    {
      primary_contact_name: contact_name,
      primary_contact_phone: (whatsapp? ? "+#{external_contact_id}" : nil),
      source: :inbound
    }
  end

  def display_name
    contact_name.presence || external_contact_id
  end

  def platform_label
    case platform
    when "whatsapp" then "WA"
    when "instagram" then "IG"
    when "facebook" then "FB"
    end
  end

  def unread_count_for(user)
    read_state = read_states.find_by(user: user)
    if read_state
      messages.where("sent_at > ?", read_state.last_read_at).count
    else
      messages.count
    end
  end

  def mark_as_read!(user)
    read_states.find_or_initialize_by(user: user).tap do |rs|
      rs.last_read_at = Time.current
      rs.save!
    end
  end
end
