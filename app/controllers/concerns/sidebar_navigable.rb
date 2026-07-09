# frozen_string_literal: true

# Preloads the current user's Folder→Note tree once per authenticated
# request so every controller sharing the layout's persistent sidebar (see
# app/views/shared/_sidebar.html.erb) can render NOTAS without repeating the
# query — mirrors the Themeable concern's before_action + helper_method
# pattern for current_theme.
#
# `.includes(:notes)` avoids an N+1 per folder when the sidebar renders each
# folder's nested notes (Bullet raises on this in test, see
# config/environments/test.rb).
module SidebarNavigable
  extend ActiveSupport::Concern

  included do
    before_action :set_sidebar_folders, if: :user_signed_in?
    helper_method :sidebar_folders
  end

  private

  def set_sidebar_folders
    @sidebar_folders = current_user.folders.includes(:notes).order(:position)
  end

  def sidebar_folders
    @sidebar_folders
  end
end
