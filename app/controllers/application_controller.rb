# frozen_string_literal: true

class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # Resolves the `theme` cookie into `current_theme` for every controller/view.
  include Themeable

  # Every controller requires an authenticated session by default. Devise
  # controllers (sessions, registrations, etc.) manage their own exceptions
  # to this internally, so this stays a blanket guard with no `except:` list.
  before_action :authenticate_user!
end
