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
    helper_method :sidebar_folders, :sidebar_boards, :sidebar_folder_open?, :sidebar_current?
  end

  private

  # T4/S5 — the folder of the note currently being viewed (NotesController#show
  # sets `@note`) is the one folder the sidebar renders expanded, so clicking
  # a note (a full page visit) never collapses its own folder. Everything else
  # keeps the collapsed-by-default render. Only sidebar-rendering requests
  # have a layout: the write actions that also set `@note` (create/update/
  # destroy, and BlocksController's block partials) answer with turbo_stream
  # fragments that never call this helper. `folder_id` is an already-loaded
  # attribute of `@note` — no extra query, so Bullet stays quiet.
  def sidebar_folder_open?(folder)
    folder.id == @note&.folder_id
  end

  # True when `path` is the page the user is looking at, so the sidebar can
  # highlight the open note or board. A full page render (GET) is that exact
  # request path. A Turbo Stream write (for example renaming the open note)
  # re-renders sidebar rows from a PATCH/POST, so there the page the user is on
  # is the same-host Referer; a missing or foreign Referer highlights nothing.
  def sidebar_current?(path)
    sidebar_current_path == path
  end

  def sidebar_current_path
    return @sidebar_current_path if defined?(@sidebar_current_path)

    # HEAD is routed like GET but `request.get?` is false for it (Brakeman VerbConfusion).
    @sidebar_current_path = request.get? || request.head? ? request.path : referer_path
  end

  def referer_path
    uri = URI.parse(request.referer.to_s)
    uri.path if uri.host == request.host
  rescue URI::InvalidURIError
    nil
  end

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
