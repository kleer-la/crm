class ContactsController < ApplicationController
  before_action :set_customer
  before_action :set_contact, only: [ :edit, :update, :destroy ]

  def new
    @contact = @customer.contacts.build
  end

  def create
    @contact = @customer.contacts.build(contact_params)

    if @contact.save
      redirect_to @customer, notice: "Contact was successfully added."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @contact.update(contact_params)
      redirect_to @customer, notice: "Contact was successfully updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @contact.remove!
    redirect_to @customer, notice: "Contact was successfully removed."
  rescue Contact::LastContactError => e
    redirect_to @customer, alert: e.message
  end

  private

  def set_customer
    @customer = Customer.find(params[:customer_id])
  end

  def set_contact
    @contact = @customer.contacts.find(params[:id])
  end

  def contact_params
    params.require(:contact).permit(:name, :email, :phone, :role_title, :primary)
  end
end
