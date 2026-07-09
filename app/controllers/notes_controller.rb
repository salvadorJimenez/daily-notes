# frozen_string_literal: true

# Root landing page (notes-core WU2 app-shell): renders the persistent
# sidebar (via SidebarNavigable/layout) plus an empty main panel until a
# Note or Board is selected (spec: app-shell "Main panel shows an empty
# state with nothing selected"). Real note content (position-ordered
# blocks) arrives in WU3 (#show).
class NotesController < ApplicationController
  def index; end

  # note-editor read-only (WU3, spec: note-editor "Blocks render in
  # position order"). Scoped to `current_user.notes` so requesting another
  # user's note raises `ActiveRecord::RecordNotFound` (404, see
  # ApplicationController#render_not_found), never leaking cross-user data.
  # `@note.blocks` is a single query (Note#blocks is already ordered by
  # `position`) — no per-block association is touched by the show partials,
  # so no `.includes` is needed to avoid an N+1 here.
  def show
    @note = current_user.notes.find(params.expect(:id))
  end
end
