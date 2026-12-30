# frozen_string_literal: true

# Root landing page (notes-core WU2 app-shell): renders the persistent
# sidebar (via SidebarNavigable/layout) plus an empty main panel until a
# Note or Board is selected (spec: app-shell "Main panel shows an empty
# state with nothing selected"). Real note content (the continuous
# document editor) arrives via #show/#create.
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

  # visual-improvements V2: see #throttle_body_saves.
  BODY_SAVES_PER_MINUTE = 120

  # The body branch of `update` and its version conflict control.
  module BodySave
    private

    # continuous-editor T1/S7: the body branch of `update`. Attributes are
    # assigned, NOT bang-saved: a rejected document (Notes::Document
    # validation) answers 422 with the model untouched — no WriteFailure
    # redirect, no partial write. A save based on a version somebody else has
    # since changed answers 409 with the current one (Notes::BodyWrite).
    # visual-improvements V2: a body-only autosave needs no HTML back, so it
    # answers an empty 204; a request that ALSO renamed the note still
    # refreshes the sidebar row and the title partial (same streams as the
    # title path; harmless no-op replaces for targets not on the page).
    def update_body
      case body_write.call
      when :conflict then render json: { body_version: @note.body_version }, status: :conflict
      when :invalid then render_body_rejected
      else
        return head :no_content, version_header unless params[:note].key?(:title)

        render_note_streams
      end
    end

    # `base_version` is the body version the sent text started from, and
    # `editor_session` names the editor that sends it.
    def body_write
      Notes::BodyWrite.new(@note, attributes: body_attributes,
                                  base_version: Integer(params[:base_version].to_s, exception: false),
                                  editor_session: params[:editor_session].to_s[/\A[\w-]{1,64}\z/])
    end
  end

  include BodySave

  before_action :set_folder, only: [:create]
  before_action :set_note, only: %i[update destroy confirm_delete]
  before_action :throttle_body_saves, only: :update

  def index; end

  # note-editor read-only (WU3, spec: note-editor). Scoped to
  # `current_user.notes` so requesting another user's note raises
  # `ActiveRecord::RecordNotFound` (404, see
  # ApplicationController#render_not_found), never leaking cross-user data.
  # The editor partial reads `note.body` (an already-loaded attribute — no
  # extra query, so Bullet stays quiet); the note's legacy blocks are NO
  # LONGER rendered (continuous-editor T7b/S5) but stay in the database
  # until the discard step (T7e/S8).
  def show
    @note = current_user.notes.find(params.expect(:id))
  end

  # spec: notes-crud "Inline note creation inside a folder" — a blank
  # "Sin título" note is created directly (no inline text-input step, unlike
  # folder creation) and opened straight in the Note Editor.
  #
  # S17 (notes-sidebar-improvements): the creation redirects to the note
  # instead of streaming the editor into `#main-panel`. The sidebar derives its
  # "open note" highlight (and the open note's folder) from the URL, and a
  # stream left the URL on the previous note: the old row stayed highlighted and
  # the new one never was. Following the redirect renders the note's own page, so
  # the URL, the editor, the highlight and the folder state agree (and the
  # sidebar-state controller keeps the scroll and the expanded folders).
  def create
    @note = @folder.notes.create!(title: nil)

    redirect_to note_path(@note), status: :see_other
  end

  # spec: notes-crud "Renaming a note via context menu" AND note-editor
  # "Note title is directly editable inline" — the same `PATCH /notes/:id`
  # endpoint serves both the sidebar row's rename form and the Note
  # Editor's inline title field (task 5.11). Both partials are always
  # attempted in the turbo_stream response; whichever target isn't
  # currently rendered on the page is a harmless no-op (Turbo silently
  # skips a `replace` whose target id isn't found), so one action correctly
  # serves either caller without needing to know which one triggered it.
  #
  # continuous-editor T1/S7: the same endpoint now also accepts
  # `body` — the note's ONE continuous rich-text document, sent as JSON
  # by editor_controller.js's debounced autosave. Authorization is
  # identical to the title path (`set_note` scopes to `current_user.notes`,
  # so another user's note is a 404, same as every other note action).
  # The `body` document is validated by Notes::Document; a rejected
  # document answers 422 and leaves the stored note untouched
  # untouched. A request WITHOUT `body` takes the exact pre-existing
  # title-only path below — unchanged behavior.
  def update
    return update_body if body_submitted?

    return head :conflict unless @note.with_lock { @note.update!(note_params) unless stale_title? }

    render_note_streams
  end

  # spec: notes-crud "Deleting a note shows plain copy" — a Note is always
  # a leaf (no children of its own), so it always gets the plain copy,
  # unlike Folder's contents-aware branch.
  #
  # notes-sidebar-improvements T5/S4: notes are the ONLY deletable type that
  # offers the "No volver a preguntar" opt-out (decision L3/L10), so this is
  # the only `confirm_delete` that passes the dialog's opt-in local.
  def confirm_delete
    render partial: 'delete_confirmations/dialog',
           locals: { name: @note.title, body_copy: PLAIN_DELETE_COPY, destroy_url: note_path(@note),
                     allow_skip_confirmation: true }
  end

  # spec: notes-crud "Confirmed delete cascades correctly" — cascade to
  # Blocks is enforced at the model layer (`Note has_many :blocks,
  # dependent: :destroy`, PR1); this action only removes the sidebar row
  # and closes the dialog frame.
  #
  # notes-sidebar-improvements T5/S4: `skip_confirmation=1` is submitted by
  # the dialog's "No volver a preguntar" checkbox (notes only), persisting
  # the per-user preference AFTER the note is actually destroyed — so a
  # failed delete never silently switches the preference on. `@note` is
  # scoped to `current_user.notes` (see `set_note`), so this write can only
  # ever target the current user, and only for a note they just deleted.
  def destroy
    @note.destroy!

    # visual-improvements V1: when the deleted note is the one open in the
    # main panel its editor is replaced by the empty state (Turbo skips a
    # `replace` whose target is not on the page, so deleting ANOTHER note
    # leaves the open one alone).
    streams = [turbo_stream.remove(@note), turbo_stream.update('delete-dialog', ''),
               turbo_stream.replace(helpers.dom_id(@note, :editor), partial: 'notes/empty_state')]
    streams.concat(skip_preference_row_streams) if params[:skip_confirmation] == '1'

    render turbo_stream: streams
  end

  private

  def set_folder
    @folder = current_user.folders.find(params.expect(:folder_id))
  end

  def set_note = @note = current_user.notes.find(params.expect(:id))

  def note_params
    params.expect(note: [:title])
  end

  # The title field names the titles it expects the note to hold, so a late or
  # retried save never replaces one written since (checked under the row lock).
  # Without them (sidebar rename) the last write wins.
  def stale_title? = params[:expected_titles]&.then { [*it, note_params[:title]].exclude?(@note.title) }

  # visual-improvements V2 (S2): the editor autosaves the whole document by
  # PATCH. With the 1.5 s debounce / 10 s max wait one active user sends
  # well under 40 saves a minute; this per-user cap (3x that) only stops a
  # broken or abusive client from saturating the server. Counted per user
  # and per clock minute in Rails.cache; only BODY saves count, so renaming
  # a note is never throttled by it. A null cache store (test, or a
  # deployment without a cache) counts nothing and never throttles.
  def throttle_body_saves
    return unless body_submitted?
    return unless body_saves_this_minute > BODY_SAVES_PER_MINUTE

    response.set_header('Retry-After', (60 - (Time.current.to_i % 60)).to_s)
    head :too_many_requests
  end

  def body_saves_this_minute
    key = "note-body-saves:#{current_user.id}:#{Time.current.to_i / 60}"
    Rails.cache.increment(key, 1, expires_in: 2.minutes) || 0
  end

  # A title sent with the body goes through the SAME strong params as the
  # title-only path (blank => default title, non-scalar => 400).
  def body_attributes
    { body: document_param }.merge(params[:note].key?(:title) ? note_params.to_h : {})
  end

  # odd/tasks/data-loss-audit.md A1 and B1: the note's version (updated_at in
  # microseconds, also rendered by notes/_editor and notes/_title), so the
  # browser can tell a page rendered before its own save from one rendered after
  # somebody else's. The server never compares it: conflicts are judged by the
  # body version, also sent, and by the expected titles.
  def version_header
    { 'X-Note-Version' => @note.updated_at.strftime('%s%6N'), 'X-Note-Body-Version' => @note.body_version.to_s }
  end

  def render_note_streams
    response.headers.merge!(version_header)
    render turbo_stream: [
      turbo_stream.replace(@note, partial: 'notes/note', locals: { note: @note }),
      turbo_stream.replace("note-title-#{@note.id}", partial: 'notes/title', locals: { note: @note })
    ]
  end

  # Only a real `note` hash can carry a body; anything else (e.g. `note=foo`)
  # falls through to the title path, which answers 400 as it always did.
  def body_submitted?
    params[:note].is_a?(ActionController::Parameters) && params[:note].key?(:body)
  end

  def render_body_rejected
    render json: { errors: @note.errors.full_messages_for(:body) }, status: :unprocessable_content
  end

  # `body` arrives as a nested Parameters object (JSON PATCH, the
  # editor's own payload) or as a JSON string (form-encoded clients).
  # Both become a plain string-keyed Hash before assignment — symbol or
  # mixed keys would fail the Notes::Document key checks. An unparseable
  # string is passed through AS the string: it fails the "must be a Hash"
  # rule and the request answers 422 instead of raising a 500.
  def document_param
    raw = params.dig(:note, :body)
    if raw.is_a?(ActionController::Parameters)
      raw.to_unsafe_h.deep_stringify_keys
    elsif raw.is_a?(String)
      JSON.parse(raw)
    else
      raw
    end
  rescue JSON::ParserError
    raw
  end

  # `destroy` is the only frame-scoped write action here — its confirm
  # button lives inside `delete_confirmations/_dialog`'s `delete-dialog`
  # frame (loaded by `confirm_delete`); `create`/`update` are not
  # frame-wrapped, so they never reach this method (see
  # WriteFailureHandling#handle_write_failure's `turbo_frame_request?`
  # branch). A Note is always a leaf, so it always gets the plain copy,
  # same as `confirm_delete`.

  # notes-sidebar-improvements T5/S4: the dialog checkbox was ticked —
  # besides persisting the per-user preference, re-render every remaining
  # note row so its context menu switches to the immediate (no-dialog)
  # delete in the SAME response — otherwise the rows already on the page
  # would keep their stale "Eliminar -> dialog" two-step until a full
  # reload, and the very next note delete would ask again (the point of
  # the preference). Rows not on the current page are no-op replaces
  # (Turbo skips missing targets). One query, then attribute-only renders
  # — Bullet-safe. Called only after `@note` (scoped to `current_user`)
  # was actually destroyed, so the write targets the current user only.
  def skip_preference_row_streams
    current_user.update!(skip_note_delete_confirmation: true)

    current_user.notes.where.not(id: @note.id).find_each.map do |remaining_note|
      turbo_stream.replace(remaining_note, partial: 'notes/note',
                                           locals: { note: remaining_note })
    end
  end

  def render_write_failure_in_frame
    return super unless action_name == 'destroy'

    render partial: 'delete_confirmations/dialog',
           locals: { name: @note.title, body_copy: PLAIN_DELETE_COPY, destroy_url: note_path(@note),
                     allow_skip_confirmation: true, write_failed: true },
           status: :unprocessable_content
  end
end
