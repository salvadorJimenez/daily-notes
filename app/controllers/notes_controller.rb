# frozen_string_literal: true

# Root landing page (notes-core WU2 app-shell): renders the persistent
# sidebar (via SidebarNavigable/layout) plus an empty main panel until a
# Note or Board is selected (spec: app-shell "Main panel shows an empty
# state with nothing selected"). Real note content (position-ordered
# blocks) arrives via #show/#create.
#
# `create`/`update` never actually fail validation in practice —
# `Note#default_title` (before_validation) defaults a blank/missing title
# to "Sin título" before the presence check ever runs — so `create!`/
# `update!` are used directly, with no validation-error branch (mirrors
# FoldersController). DB-level write failures are still handled by
# `WriteFailureHandling` (see app/controllers/concerns).
class NotesController < ApplicationController
  include WriteFailureHandling
  include DeleteConfirmable

  before_action :set_folder, only: [:create]
  before_action :set_note, only: %i[update destroy confirm_delete]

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

  # spec: notes-crud "Inline note creation inside a folder" — a blank
  # "Sin título" note is created directly (no inline text-input step, unlike
  # folder creation) and opened straight in the Note Editor via a
  # turbo_stream update of `#main-panel`, without a full page navigation.
  def create
    @note = @folder.notes.create!(title: nil)

    render turbo_stream: [
      turbo_stream.append("folder-#{@folder.id}-notes", partial: 'notes/note', locals: { note: @note }),
      turbo_stream.update('main-panel', partial: 'notes/editor', locals: { note: @note })
    ]
  end

  # spec: notes-crud "Renaming a note via context menu" AND note-editor
  # "Note title is directly editable inline" — the same `PATCH /notes/:id`
  # endpoint serves both the sidebar row's rename form and the Note
  # Editor's inline title field (task 5.11). Both partials are always
  # attempted in the turbo_stream response; whichever target isn't
  # currently rendered on the page is a harmless no-op (Turbo silently
  # skips a `replace` whose target id isn't found), so one action correctly
  # serves either caller without needing to know which one triggered it.
  def update
    @note.update!(note_params)

    render turbo_stream: [
      turbo_stream.replace(@note, partial: 'notes/note', locals: { note: @note }),
      turbo_stream.replace("note-title-#{@note.id}", partial: 'notes/title', locals: { note: @note })
    ]
  end

  # spec: notes-crud "Deleting a note shows plain copy" — a Note is always
  # a leaf (no children of its own), so it always gets the plain copy,
  # unlike Folder's contents-aware branch.
  def confirm_delete
    render partial: 'delete_confirmations/dialog',
           locals: { name: @note.title, body_copy: PLAIN_DELETE_COPY, destroy_url: note_path(@note) }
  end

  # spec: notes-crud "Confirmed delete cascades correctly" — cascade to
  # Blocks is enforced at the model layer (`Note has_many :blocks,
  # dependent: :destroy`, PR1); this action only removes the sidebar row
  # and closes the dialog frame.
  def destroy
    @note.destroy!

    render turbo_stream: [
      turbo_stream.remove(@note),
      turbo_stream.update('delete-dialog', '')
    ]
  end

  private

  def set_folder
    @folder = current_user.folders.find(params.expect(:folder_id))
  end

  def set_note
    @note = current_user.notes.find(params.expect(:id))
  end

  def note_params
    params.expect(note: [:title])
  end

  # `destroy` is the only frame-scoped write action here — its confirm
  # button lives inside `delete_confirmations/_dialog`'s `delete-dialog`
  # frame (loaded by `confirm_delete`); `create`/`update` are not
  # frame-wrapped, so they never reach this method (see
  # WriteFailureHandling#handle_write_failure's `turbo_frame_request?`
  # branch). A Note is always a leaf, so it always gets the plain copy,
  # same as `confirm_delete`.
  def render_write_failure_in_frame
    return super unless action_name == 'destroy'

    render partial: 'delete_confirmations/dialog',
           locals: { name: @note.title, body_copy: PLAIN_DELETE_COPY, destroy_url: note_path(@note),
                     write_failed: true },
           status: :unprocessable_content
  end
end
