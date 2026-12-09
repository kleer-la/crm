require "test_helper"

class ProposalsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = create(:user)
    sign_in(@user)
    @customer = create(:customer)
    @proposal = create(:proposal, linkable: @customer, responsible_consultant: @user)
  end

  # Index
  test "index lists proposals" do
    get proposals_path
    assert_response :success
    assert_includes response.body, @proposal.title
  end

  test "index filters by status" do
    create(:proposal, linkable: @customer, responsible_consultant: @user, status: :sent, title: "Sent Proposal")
    get proposals_path(status: "sent")
    assert_response :success
    assert_includes response.body, "Sent Proposal"
    assert_not_includes response.body, @proposal.title
  end

  test "index filters by search" do
    create(:proposal, linkable: @customer, responsible_consultant: @user, title: "Unrelated Prop")
    get proposals_path(search: @proposal.title)
    assert_response :success
    assert_includes response.body, @proposal.title
    assert_not_includes response.body, "Unrelated Prop"
  end

  test "index sorts by title" do
    create(:proposal, linkable: @customer, responsible_consultant: @user, title: "Alpha Proposal")
    create(:proposal, linkable: @customer, responsible_consultant: @user, title: "Zulu Proposal")
    get proposals_path(sort: "title", dir: "asc")
    assert_response :success
    alpha_pos = response.body.index("Alpha Proposal")
    zulu_pos = response.body.index("Zulu Proposal")
    assert alpha_pos < zulu_pos, "Alpha should appear before Zulu in ascending order"
  end

  test "index combines filter and sort" do
    create(:proposal, linkable: @customer, responsible_consultant: @user, status: :sent, title: "Zulu Sent")
    create(:proposal, linkable: @customer, responsible_consultant: @user, status: :sent, title: "Alpha Sent")
    get proposals_path(status: "sent", sort: "title", dir: "asc")
    assert_response :success
    assert_includes response.body, "Alpha Sent"
    assert_includes response.body, "Zulu Sent"
    assert_not_includes response.body, @proposal.title
    assert response.body.index("Alpha Sent") < response.body.index("Zulu Sent")
  end

  # Show
  test "show displays proposal" do
    get proposal_path(@proposal)
    assert_response :success
    assert_includes response.body, @proposal.title
    assert_includes response.body, @proposal.description
  end

  # New / Create
  test "new renders form" do
    get new_proposal_path
    assert_response :success
  end

  test "new pre-fills linkable from params" do
    get new_proposal_path(linkable_type: "Customer", linkable_id: @customer.id)
    assert_response :success
  end

  test "create with valid params" do
    assert_difference "Proposal.count", 1 do
      post proposals_path, params: {
        proposal: {
          title: "New Proposal",
          description: "A detailed description of the proposal",
          linkable_type: "Customer",
          linkable_id: @customer.id,
          responsible_consultant_id: @user.id,
          estimated_value: 15000
        }
      }
    end

    assert_redirected_to proposal_path(Proposal.last)
    assert_equal "A detailed description of the proposal", Proposal.last.description
  end

  test "new from a conversation carries it in the form" do
    conversation = create(:conversation, contact_name: "Laura Gomez", linkable: @customer)

    get new_proposal_path(linkable_type: "Customer", linkable_id: @customer.id, conversation_id: conversation.id)

    assert_response :success
    assert_includes response.body, "conversation with"
    assert_select "input[name='conversation_id'][value='#{conversation.id}']"
    assert_select "select[name='proposal[responsible_consultant_id]'] option[selected][value='#{@user.id}']"
  end

  test "create from a conversation records it in the proposal's activity" do
    conversation = create(:conversation, contact_name: "Laura Gomez", linkable: @customer)

    post proposals_path, params: {
      conversation_id: conversation.id,
      proposal: {
        title: "From chat", description: "Asked on WhatsApp", linkable_type: "Customer", linkable_id: @customer.id,
        responsible_consultant_id: @user.id
      }
    }

    proposal = Proposal.find_by!(title: "From chat")
    assert_redirected_to proposal_path(proposal)
    assert_equal conversation, proposal.conversation
    log = proposal.activity_logs.find_by(content: "Created from Whatsapp conversation with Laura Gomez")
    assert log, "expected an activity log entry for the conversation"
    assert_equal @user, log.user
  end

  test "show links to the source conversation" do
    conversation = create(:conversation, contact_name: "Laura Gomez", linkable: @customer)
    @proposal.update!(conversation: conversation)

    get proposal_path(@proposal)

    assert_response :success
    assert_select "a[href=?]", conversation_path(conversation), text: "Whatsapp with Laura Gomez"
  end

  test "show has no source conversation for proposals created elsewhere" do
    get proposal_path(@proposal)
    assert_not_includes response.body, "Source conversation"
  end

  test "create without description re-renders form" do
    assert_no_difference "Proposal.count" do
      post proposals_path, params: {
        proposal: {
          title: "No Desc Proposal",
          description: "",
          linkable_type: "Customer",
          linkable_id: @customer.id,
          responsible_consultant_id: @user.id
        }
      }
    end

    assert_response :unprocessable_entity
  end

  test "create with invalid params re-renders form" do
    assert_no_difference "Proposal.count" do
      post proposals_path, params: {
        proposal: { title: "" }
      }
    end

    assert_response :unprocessable_entity
  end

  # Edit / Update
  test "edit renders form" do
    get edit_proposal_path(@proposal)
    assert_response :success
  end

  test "update with valid params" do
    patch proposal_path(@proposal), params: {
      proposal: { title: "Updated Title", description: "Updated description" }
    }

    assert_redirected_to proposal_path(@proposal)
    assert_equal "Updated Title", @proposal.reload.title
    assert_equal "Updated description", @proposal.description
  end

  # Destroy
  test "destroy deletes proposal" do
    assert_difference "Proposal.count", -1 do
      delete proposal_path(@proposal)
    end

    assert_redirected_to proposals_path
  end

  test "destroy logs the deletion on the linked company" do
    delete proposal_path(@proposal)

    log = @customer.activity_logs.order(:id).last
    assert_equal "Proposal deleted: #{@proposal.title}", log.content
    assert_equal @user, log.user
  end

  test "destroy refuses a proposal that is not a draft" do
    @proposal.update!(status: :sent)

    assert_no_difference "Proposal.count" do
      delete proposal_path(@proposal)
    end

    assert_redirected_to proposal_path(@proposal)
    assert_equal "Only draft proposals can be deleted.", flash[:alert]
  end

  test "show offers delete only for drafts" do
    get proposal_path(@proposal)
    assert_select "form[action='#{proposal_path(@proposal)}'] input[name=_method][value=delete]"

    @proposal.update!(status: :sent)
    get proposal_path(@proposal)
    assert_select "form[action='#{proposal_path(@proposal)}'] input[name=_method][value=delete]", count: 0
  end

  test "destroy with linked tasks shows error" do
    create(:task, linkable: @proposal)

    assert_no_difference "Proposal.count" do
      delete proposal_path(@proposal)
    end

    assert_redirected_to proposal_path(@proposal)
  end

  # Mark as Won
  test "mark_won with reason" do
    patch mark_won_proposal_path(@proposal), params: {
      proposal: { win_loss_reason: "Best price" }
    }

    assert_redirected_to proposal_path(@proposal)
    assert_equal "won", @proposal.reload.status
    assert_equal "Best price", @proposal.win_loss_reason
    assert_equal Date.current, @proposal.actual_close_date
  end

  test "mark_won without reason fails" do
    patch mark_won_proposal_path(@proposal), params: {
      proposal: { win_loss_reason: "" }
    }

    assert_redirected_to proposal_path(@proposal)
    assert_equal "draft", @proposal.reload.status
  end

  test "mark_won on proposal linked to disqualified prospect fails" do
    prospect = create(:prospect, :disqualified)
    proposal = create(:proposal, linkable: prospect, responsible_consultant: @user)

    patch mark_won_proposal_path(proposal), params: {
      proposal: { win_loss_reason: "Great" }
    }

    assert_redirected_to proposal_path(proposal)
    assert_equal "draft", proposal.reload.status
  end

  # Mark as Lost
  test "mark_lost with reason" do
    patch mark_lost_proposal_path(@proposal), params: {
      proposal: { win_loss_reason: "Too expensive" }
    }

    assert_redirected_to proposal_path(@proposal)
    assert_equal "lost", @proposal.reload.status
    assert_equal "Too expensive", @proposal.win_loss_reason
    assert_equal Date.current, @proposal.actual_close_date
  end

  test "mark_lost without reason fails" do
    patch mark_lost_proposal_path(@proposal), params: {
      proposal: { win_loss_reason: "" }
    }

    assert_redirected_to proposal_path(@proposal)
    assert_equal "draft", @proposal.reload.status
  end

  # Client context
  test "client_context lists the client's open proposals and value range" do
    @proposal.update!(title: "Current one", estimated_value: 5_000)
    create(:proposal, linkable: @customer, responsible_consultant: @user, status: :sent, title: "Other open", estimated_value: 2_000)
    create(:proposal, linkable: @customer, responsible_consultant: @user, status: :won, win_loss_reason: "ok", title: "Old win", estimated_value: 8_000)
    create(:proposal, linkable: create(:customer), responsible_consultant: @user, status: :sent, title: "Someone else")

    get client_context_proposals_path(linkable_type: "Customer", linkable_id: @customer.id, exclude_id: @proposal.id)

    assert_response :success
    assert_includes response.body, %(id="client_context")
    assert_includes response.body, "Other open"
    assert_not_includes response.body, "Current one"
    assert_not_includes response.body, "Someone else"
    assert_not_includes response.body, ">Old win<", "closed proposals are not listed as open"
    assert_includes response.body, "$2,000.00 – $8,000.00"
    assert_includes response.body, "average $8,000.00"
  end

  test "client_context says so when the client has no other proposals" do
    get client_context_proposals_path(linkable_type: "Customer", linkable_id: @customer.id, exclude_id: @proposal.id)

    assert_response :success
    assert_includes response.body, "No other proposals for this client."
  end

  test "client_context ignores unknown linkable types" do
    get client_context_proposals_path(linkable_type: "User", linkable_id: @user.id)

    assert_response :success
    assert_includes response.body, %(id="client_context")
    assert_not_includes response.body, "Context for"
  end

  test "edit shows the context of the linked client" do
    create(:proposal, linkable: @customer, responsible_consultant: @user, status: :sent, title: "Sibling proposal")

    get edit_proposal_path(@proposal)

    assert_response :success
    assert_includes response.body, "Context for #{@customer.company_name}"
    assert_includes response.body, "Sibling proposal"
  end

  test "new from a client page shows that client's context" do
    create(:proposal, linkable: @customer, responsible_consultant: @user, status: :sent, title: "Sibling proposal")

    get new_proposal_path(linkable_type: "Customer", linkable_id: @customer.id)

    assert_response :success
    assert_includes response.body, "Sibling proposal"
  end

  # Mark as No response
  test "mark_no_response closes the proposal without a reason" do
    @proposal.update!(status: :sent)

    patch mark_no_response_proposal_path(@proposal)

    assert_redirected_to proposal_path(@proposal)
    assert_equal "no_response", @proposal.reload.status
    assert_nil @proposal.win_loss_reason
    assert_equal Date.current, @proposal.actual_close_date
  end

  test "mark_no_response does not reopen or overwrite a closed proposal" do
    @proposal.update!(status: :lost, win_loss_reason: "Too expensive")

    patch mark_no_response_proposal_path(@proposal)

    assert_redirected_to proposal_path(@proposal)
    assert_equal "lost", @proposal.reload.status
    assert_equal "Proposal is already closed.", flash[:alert]
  end

  # Claiming inbound leads
  def intake_user
    User.find_by(email: User::INTAKE_EMAIL) || create(:user, email: User::INTAKE_EMAIL, name: "Intake")
  end

  test "claim hands an inbound lead and its prospect to the current user" do
    intake = intake_user
    prospect = create(:prospect, responsible_consultant: intake)
    lead = create(:proposal, linkable: prospect, responsible_consultant: intake)

    patch claim_proposal_path(lead)

    assert_redirected_to proposal_path(lead)
    assert_equal @user, lead.reload.responsible_consultant
    assert_equal @user, prospect.reload.responsible_consultant
  end

  test "claim keeps a customer's own responsible consultant" do
    owner = create(:user)
    customer = create(:customer, responsible_consultant: owner)
    lead = create(:proposal, linkable: customer, responsible_consultant: intake_user)

    patch claim_proposal_path(lead)

    assert_equal @user, lead.reload.responsible_consultant
    assert_equal owner, customer.reload.responsible_consultant
  end

  test "claim refuses a proposal already owned by a person" do
    other = create(:user)
    @proposal.update!(responsible_consultant: other)

    patch claim_proposal_path(@proposal)

    assert_equal other, @proposal.reload.responsible_consultant
    assert_equal "This proposal is not an unclaimed inbound lead.", flash[:alert]
  end

  test "show offers take it only for unclaimed inbound leads" do
    get proposal_path(@proposal)
    assert_not_includes response.body, "Take it"

    lead = create(:proposal, linkable: @customer, responsible_consultant: intake_user)
    get proposal_path(lead)
    assert_includes response.body, "Take it"
  end

  test "show offers mark as no response for an open proposal" do
    get proposal_path(@proposal)
    assert_response :success
    assert_includes response.body, "Mark as No response"
  end

  test "show hides edit and close actions for a no_response proposal" do
    @proposal.update!(status: :no_response)

    get proposal_path(@proposal)
    assert_response :success
    assert_includes response.body, "No response"
    assert_not_includes response.body, "Mark as No response"
    assert_not_includes response.body, "Mark as Lost"
    assert_not_includes response.body, edit_proposal_path(@proposal)
  end

  # Duplicate
  test "duplicate opens a prefilled form without saving anything" do
    other = create(:user)
    source = create(:proposal, linkable: @customer, responsible_consultant: other, title: "Original XYZ",
                               description: "Copied desc", estimated_value: 1234)

    assert_no_difference "Proposal.count" do
      get new_proposal_path(duplicate_of: source.id)
    end

    assert_response :success
    assert_select "[data-testid=duplicate-notice]", /Copy of\s+Original XYZ/
    assert_select "input[name='proposal[title]'][value='Original XYZ']"
    assert_select "input[name=duplicate_of][value='#{source.id}']"
    assert_select "select[name='proposal[responsible_consultant_id]'] option[selected][value='#{@user.id}']"
    assert_select "a[href='#{proposal_path(source)}']", text: "Cancel"
  end

  test "creating from a duplicate logs the source proposal" do
    assert_difference "Proposal.count", 1 do
      post proposals_path, params: { duplicate_of: @proposal.id, proposal: {
        title: "Copy", description: "d", linkable_type: "Customer", linkable_id: @customer.id,
        responsible_consultant_id: @user.id
      } }
    end

    copy = Proposal.order(:id).last
    assert_redirected_to proposal_path(copy)
    assert copy.activity_logs.exists?(content: "Duplicated from proposal: #{@proposal.title}")
  end

  test "show links duplicate to the new form instead of posting" do
    get proposal_path(@proposal)
    assert_select "a[href='#{new_proposal_path(duplicate_of: @proposal.id)}']", text: "Duplicate"
    assert_select "form[action$='/duplicate']", count: 0
  end

  # Archive Document
  test "archive_document archives current and sets new url" do
    @proposal.update!(current_document_url: "https://old.example.com/doc")

    assert_difference "DocumentVersion.count", 1 do
      post archive_document_proposal_path(@proposal), params: {
        label: "V1",
        new_url: "https://new.example.com/doc"
      }
    end

    assert_redirected_to proposal_path(@proposal)
    assert_equal "https://new.example.com/doc", @proposal.reload.current_document_url

    version = @proposal.document_versions.last
    assert_equal "V1", version.label
    assert_equal "https://old.example.com/doc", version.url
    assert_equal @user, version.archived_by
  end

  test "archive_document with no current url fails" do
    post archive_document_proposal_path(@proposal), params: {
      label: "V1",
      new_url: "https://example.com/doc"
    }

    assert_redirected_to proposal_path(@proposal)
    assert_equal "No document link to archive.", flash[:alert]
  end

  # Archive prompt
  test "show displays archive prompt when document url exists" do
    @proposal.update!(current_document_url: "https://docs.example.com/proposal")
    get proposal_path(@proposal)
    assert_response :success
    assert_includes response.body, "Replace & archive"
    assert_includes response.body, "archive-modal"
    assert_includes response.body, "Archive label"
  end

  test "show does not display archive prompt when no document url" do
    @proposal.update_column(:current_document_url, nil)
    get proposal_path(@proposal)
    assert_response :success
    assert_includes response.body, "No document link set."
    assert_not_includes response.body, "archive-modal"
  end

  # Auth
  test "unauthenticated user cannot access proposals" do
    delete logout_path
    get proposals_path
    assert_redirected_to login_path
  end
end
