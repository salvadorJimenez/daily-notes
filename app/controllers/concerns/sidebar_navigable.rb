# frozen_string_literal: true

# Preloads the current user's Folder→Note tree and flat Board list once per
# authenticated request so every controller sharing the layout's persistent
# sidebar (see app/views/shared/_sidebar.html.erb) can render NOTAS/TABLEROS
# without repeating the query — mirrors the Themeable concern's
# before_action + helper_method pattern for current_theme.
#
# `.includes(:notes)` avoids an N+1 per folder when the sidebar renders each
# folder's nested notes (Bullet raises on this in test, see
# config/environments/test.rb). Boards render as a flat list in TABLEROS
# (spec: app-shell "TABLEROS renders the real Board list" — no nested
# tree, unlike Folder→Note), so `@sidebar_boards` needs no `.includes`.
module SidebarNavigable
  extend ActiveSupport::Concern

  included do
    before_action :set_sidebar_folders, if: :user_signed_in?
    before_action :set_sidebar_boards, if: :user_signed_in?
    helper_method :sidebar_folders, :sidebar_boards
  end

  private

  def set_sidebar_folders
    @sidebar_folders = current_user.folders.includes(:notes).order(:position)
  end

  def sidebar_folders
    @sidebar_folders
  end

  def set_sidebar_boards
    @sidebar_boards = current_user.boards.order(:position)
  end

  def sidebar_boards
    @sidebar_boards
  end
end
