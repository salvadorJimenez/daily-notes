# frozen_string_literal: true

class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # Resolves the `theme` cookie into `current_theme` for every controller/view.
  include Themeable

  # Preloads the current user's Folder→Note tree for the persistent sidebar
  # (no-op while signed out, e.g. on the Devise auth screens).
  include SidebarNavigable

  # Every controller requires an authenticated session by default. Devise
  # controllers (sessions, registrations, etc.) manage their own exceptions
  # to this internally, so this stays a blanket guard with no `except:` list.
  before_action :authenticate_user!

  # Scoped lookups (`current_user.notes.find(id)`, etc. — see
  # spec/models/user_spec.rb "exposes a user-scoped lookup chain for
  # authorization") raise `RecordNotFound` for another user's record. This
  # renders the standard 404 (matching config.action_dispatch.show_exceptions
  # = :rescuable's default in every other environment) while logging the
  # denied lookup, mirroring the auth-failure logging pattern in
  # Warden::Manager.after_failed_fetch (see spec/requests/warden_logging_spec.rb).
  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found

  private

  def render_not_found(exception)
    Log.warn('record not found', message: exception.message, path: request.path)
    render file: Rails.public_path.join('404.html'), status: :not_found, layout: false
  end
end
