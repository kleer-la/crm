class ApplicationController < ActionController::Base
  allow_browser versions: :modern
  stale_when_importmap_changes

  before_action :require_authenticated_user
  before_action :require_active_role

  helper_method :current_user

  private

  def current_user
    @current_user ||= User.find_by(id: session[:user_id]) if session[:user_id]
  end

  def require_authenticated_user
    unless current_user
      store_return_to
      redirect_to login_path, alert: "Please sign in to continue."
    end
  end

  # Where to go back after signing in: the page that asked for a login (the
  # MCP consent screen, or a link someone was sent). Only same-site paths, so
  # it cannot be turned into an open redirect.
  def store_return_to
    session[:return_to] = request.fullpath if request.get? && safe_return_path?(request.fullpath)
  end

  def safe_return_path?(path)
    path.is_a?(String) && path.start_with?("/") && !path.start_with?("//") && !path.include?("\\")
  end

  def require_active_role
    return unless current_user

    if !current_user.active?
      reset_session
      redirect_to login_path, alert: "Your account has been deactivated."
    elsif current_user.pending?
      redirect_to pending_approval_path
    end
  end

  def require_admin
    unless current_user&.admin?
      redirect_to root_path, alert: "You are not authorized to access this page."
    end
  end
end
