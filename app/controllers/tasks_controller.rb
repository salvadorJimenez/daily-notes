# frozen_string_literal: true

# Task CRUD (boards-core WU2 create + WU3 task-detail, spec: board-view
# "Inline quick-add for task cards per column", task-detail). `create` serves
# both the column's in-place composer (name only) and the creation dialog
# that `new` renders (boards-redesign B10: name, description and column; the
# request carrying `column_id` is what tells them apart). `show`/`update`/
# `destroy`/`confirm_delete` are WU3's Task Detail modal: `show` loads the
# edit form into the `task-detail-dialog` Turbo Frame (reuses
# `dialog_controller.js`, zero new Stimulus controllers — design.md
# decision #5); `update` is the explicit Save (name/description edit +
# Column move); `confirm_delete`/`destroy` reuse the same
# `delete_confirmations/_dialog` two-step as Folder/Note. `Task#default_name`
# (before_validation) defaults a blank/missing name to "Sin título" before
# the presence check ever runs — so `save!` (via
# `PositionRetryable#save_with_position_retry!`) is used directly (mirrors
# ColumnsController), with the build+retry split letting a concurrent
# `RecordNotUnique` on `(column_id, position)` retry once instead of losing
# the write — see `PositionRetryable`. `position` is assigned by
# `Positionable` (append-only, max + 1), not computed here. DB-level write
# failures are still handled by `WriteFailureHandling`, redirecting back to
# the owning board (not `root_path`) so a failure doesn't bounce the user
# out of the board they were working in.
class TasksController < ApplicationController
  include WriteFailureHandling
  include DeletedReferences
  include PositionRetryable
  include DeleteConfirmable

  # What the task dialogs send. The checklist comes as an indexed hash of rows.
  DIALOG_PARAMS = [:name, :description, :column_id, :due_on,
                   { label_ids: [], checklist_items_attributes: [%i[id text done _destroy]] }].freeze

  # Everything only `new`/`create` need (boards-redesign B10, S10): the
  # permitted params, the target column, the response streams and the
  # composer's failure response.
  module Creation
    private

    # The composer sends `:name` only; the creation dialog sends the rest of
    # `DIALOG_PARAMS`.
    def task_params
      permitted = params.expect(task: DIALOG_PARAMS)
      permitted[:name] = single_line(permitted[:name]) if permitted.key?(:name)
      permitted
    end

    # A name is one line, whatever the multiline composer field sends.
    def single_line(name) = name.to_s.gsub(/\s*[\r\n]+\s*/, ' ').strip

    # The column chosen in the creation dialog, limited to the composer's own
    # board (same cross-board guard as `resolve_task_target_column!`); the
    # composer's column otherwise.
    def creation_target_column
      column_id = task_params[:column_id]
      column_id.present? ? @column.board.columns.find(column_id) : @column
    end

    def task_created_streams
      streams = [
        turbo_stream.append("column-#{@task.column_id}-tasks", partial: 'tasks/task', locals: { task: @task }),
        column_count_stream(@task.column)
      ]
      streams + close_dialog_streams
    end

    # The composer's form is not frame-wrapped: the default redirect would
    # reload the board and lose the typed name, so answer it with a plain 422
    # (composer_controller.js keeps the text and shows the error).
    def handle_write_failure(exception)
      return super unless action_name == 'create' && !turbo_frame_request? && request.format.turbo_stream?

      Log.warn('write action failed', message: exception.message, path: request.path, method: request.method)
      head :unprocessable_content
    end
  end

  # What keeps the board right after a task changes: its card and the column
  # header counts.
  module CardStreams
    private

    # `turbo_stream.replace` swaps a DOM node IN PLACE — it never relocates a
    # node between different parent containers. That is correct for a plain
    # name/description edit (the card must stay exactly where it was in its
    # column's list), but WRONG for a Column move: the card would keep
    # rendering inside its old column's `<ul>` until a full reload. When the
    # column actually changed (`saved_change_to_column_id?`, set by the save
    # just above), remove the card from wherever it is and append it to the
    # END of its new column's list instead — matching `Positionable`'s
    # append-only DB semantics. Both columns' counts change with the move.
    def task_render_streams
      unless @task.saved_change_to_column_id?
        return [turbo_stream.replace(@task, partial: 'tasks/task', locals: { task: @task })]
      end

      source_column = @task.board.columns.find(@task.column_id_before_last_save)

      [
        turbo_stream.remove(@task),
        turbo_stream.append("column-#{@task.column_id}-tasks", partial: 'tasks/task', locals: { task: @task }),
        column_count_stream(source_column),
        column_count_stream(@task.column)
      ]
    end

    # The column header's card count (columns/_column.html.erb), recounted in
    # the database after the write.
    def column_count_stream(column)
      turbo_stream.update("column-#{column.id}-count", column.tasks.count.to_s)
    end
  end

  # Each rendering of a task dialog has a token, echoed when a failed save renders
  # it again. A late answer then closes only the dialog that was saved, never one
  # opened since (odd/tasks/data-loss-audit.md E1).
  module DialogInstance
    extend ActiveSupport::Concern

    included { helper_method :task_dialog_token }

    private

    def sent_dialog_token = params[:dialog_token].to_s[/\A\h{16}\z/]

    def task_dialog_token = @task_dialog_token ||= sent_dialog_token || SecureRandom.hex(8)

    # Nothing for a request no dialog sent (card rename, composer).
    def close_dialog_streams
      return [] unless sent_dialog_token

      [turbo_stream.remove("task-dialog-#{sent_dialog_token}")]
    end
  end

  # Version conflict control of `update` (odd/tasks/data-loss-audit.md T6).
  module VersionCheck
    private

    # Checked and written under the row lock. The version the card had before,
    # or nil when the dialog is stale and nothing was written.
    def save_unless_stale
      @task.writing_edit_token = sent_dialog_token

      Task.transaction do
        @task.lock!
        version = @task.edit_version
        apply_task_changes
        next if @task.stale_edit?(params[:edit_version])

        save_with_position_retry!(@task)
        version
      end
    end

    def apply_task_changes
      move_to_selected_column
      @task.assign_attributes(without_deleted_items(task_update_params.except(:column_id, :label_ids)))
      choose_labels(@task.board, task_update_params[:label_ids])
    end

    # The dialog again, with the typed values and the current version: saving
    # it once more overwrites on purpose.
    def render_edit_conflict
      response.set_header('X-Form-Rerendered', 'true')
      render 'tasks/show', formats: :html, locals: { conflict: true }, status: :conflict
    end

    # For a change made without a dialog (card rename): the browser moves a
    # draft it keeps of this card along with its own edit (task_draft_controller.js).
    def report_own_edit(version_before)
      return if sent_dialog_token

      response.set_header('X-Task-Edit', "#{@task.id} #{version_before} #{@task.edit_version}")
    end
  end

  # The labels picked in a task dialog (boards-redesign B5), saved with the task.
  module LabelChoice
    private

    # Only `board`'s own labels can be chosen: any other id raises
    # `ActiveRecord::RecordNotFound` (404) before anything is written, except a
    # deleted label's (`DeletedReferences`). A request without `:label_ids`
    # (composer, card rename) leaves them alone.
    def choose_labels(board, ids)
      @task.chosen_labels = board.labels.find(without_deleted(Label, ids.compact_blank.uniq)) if ids
    end
  end

  # After WriteFailureHandling, so `handle_write_failure` can `super` into it.
  include Creation
  include CardStreams
  include LabelChoice
  include DialogInstance
  include VersionCheck

  before_action :set_column, only: %i[new create reorder]
  before_action :set_task, only: %i[show update destroy confirm_delete move]

  # spec: task-detail "Task Detail modal opens pre-filled", "Column field
  # lists the board's own columns" — `@task.board.columns` (already ordered
  # by `position`, see `Board#columns`) is read directly in the view; no
  # ivar juggling needed beyond `@task` itself.
  def show; end

  # boards-redesign B10: the creation dialog, prefilled with the name typed in
  # the composer. Builds nothing in the database.
  def new
    @task = Task.new(column: @column, name: single_line(params[:name]))
  end

  # The composer stays open after each card, so the response never replaces
  # it: append the card and refresh the column's count.
  def create
    @task = creation_target_column.tasks.build(without_deleted_items(task_params.except(:column_id, :label_ids)))
    choose_labels(@task.column.board, task_params[:label_ids])
    save_with_position_retry!(@task)

    render turbo_stream: task_created_streams
  end

  # spec: task-detail "Changing and saving the Column field moves the task",
  # "Saving without changing the column leaves it unchanged"; boards-crud
  # "Renaming a task via context menu" — explicit Save (PATCH), no autosave.
  # `position` is only reset to `nil` (re-appended by `Positionable` at the
  # end of the target column) when the selected column actually differs from
  # the task's current one; editing only name/description must never
  # reshuffle the task within its current column. Serves BOTH the full Task
  # Detail modal Save (name/description/column, always sends `column_id`)
  # AND the card's lighter-weight context-menu rename (name only, WU4 task
  # 4.5/4.6) — only a dialog sends a `dialog_token`, so only then is one closed.
  # A dialog also sends the version it shows, and is refused (409) when saving it
  # would overwrite what changed since (VersionCheck).
  def update
    version_before = save_unless_stale

    return render_edit_conflict unless version_before

    report_own_edit(version_before)
    render turbo_stream: task_render_streams + close_dialog_streams
  end

  # spec: task-detail "Persistent delete link in the modal footer" — a Task
  # is always a leaf (no children of its own), so it always gets the plain
  # copy, mirroring NotesController#confirm_delete.
  def confirm_delete
    render partial: 'delete_confirmations/dialog',
           locals: { name: @task.name, body_copy: PLAIN_DELETE_COPY, destroy_url: task_path(@task) }
  end

  # Closes BOTH the delete dialog and the deleted task's own dialog — the
  # trigger link lives inside the (still open) task dialog, so deleting must
  # dismiss the confirmation AND the modal it was opened from, and no dialog
  # of another task (E1).
  def destroy
    @task.destroy!

    render turbo_stream: [
      turbo_stream.remove(@task),
      column_count_stream(@task.column),
      turbo_stream.update('delete-dialog', ''),
      turbo_stream.remove_all(".task-detail-dialog[data-task-id='#{@task.id}']")
    ]
  end

  # spec: task-reorder "Reorder shifts sibling positions contiguously
  # within a column", reorder-persistence "A drop persists via a server
  # request"/"Reorder is atomic across the affected sibling scope".
  # `@column.tasks.first` is any member of the scope `reposition_scope!`
  # (Positionable) needs to resolve the sibling collection — mirrors
  # `ColumnsController#reorder`/`BlocksController#reorder` exactly. A
  # cross-user/foreign/partial `ids[]` (crafted request) is rejected by
  # `reposition_scope!`'s own membership guard
  # (`ActiveRecord::RecordNotFound`), already handled as a non-redirecting
  # 404 by `ApplicationController#render_not_found`.
  def reorder
    @column.tasks.first&.reposition_scope!(params[:ids])
    head :ok
  end

  # spec: task-reorder "Tasks are drag-movable across columns of the same
  # board", "Cross-board task drag move is rejected identically to the
  # modal guard", reorder-persistence "Reorder is atomic across the
  # affected sibling scope". A SECOND, drag-based way to move a Task
  # between Columns of the same Board — coexists with `#update`'s modal
  # Column-select move (`move_to_selected_column`, below) without touching
  # it. Both paths resolve the target Column through the shared
  # `resolve_task_target_column!` (not `current_user.columns.find`), so a
  # crafted `column_id` belonging to a DIFFERENT board — even one the
  # current user also owns — raises `ActiveRecord::RecordNotFound` (404,
  # non-redirecting) exactly like the modal move; see the shared
  # "cross-board move guard" request-spec coverage proving both paths reject
  # it the same way.
  #
  # `target_column.lock!` (`SELECT ... FOR UPDATE` on the Column row
  # itself) serializes two concurrent drags into the same destination
  # column. Reassigning `@task.column` and nilling `@task.position` before
  # `save!` (rather than leaving its old position in place) guarantees the
  # save can never collide with the unique `(column_id, position)` index —
  # `Positionable`'s append-only `before_validation` computes a fresh
  # `MAX(position) + 1` within the target column, so whatever value it
  # picks up front is always safe; `reposition_scope!` immediately
  # overwrites it (and everything else in the target scope) with the exact
  # `ids[]` order the drop produced, so the temporary append position is
  # never user-visible. `@task` is already a member of the target scope by
  # the time `reposition_scope!` runs (its `column_id` was just updated),
  # so calling it directly on `@task` — instead of re-querying
  # `target_column.tasks.first` — needs no extra query.
  #
  # Both writes run inside ONE transaction (`Positionable#reposition_scope!`
  # opens its own `Task.transaction do`, which joins this one instead of
  # opening a separate one) — a mid-failure (e.g. the membership guard
  # inside `reposition_scope!` rejecting a crafted `ids[]`) rolls back the
  # column reassignment too, leaving BOTH the source and target columns
  # exactly as they were before the request.
  #
  # design.md's Data Flow ("Source column keeps its now-gapped positions —
  # harmless") is the deliberate choice here: only the TARGET column's
  # scope is renumbered — the source column is never touched, so its
  # remaining Tasks simply keep their pre-move positions (a harmless gap
  # where the moved Task used to be; the unique index still holds, and a
  # future append there still resolves via `MAX(position) + 1`).
  def move
    target_column = resolve_task_target_column!(params.expect(:column_id))

    Task.transaction do
      target_column.lock!
      @task.column = target_column
      @task.position = nil
      @task.save!
      @task.reposition_scope!(params[:ids])
    end

    head :ok
  end

  private

  # Only reassigns `@task.column` (and nils `position` so `Positionable`
  # re-appends it at the end of the target column) when the selected column
  # actually differs from the task's current one — a no-op Save (editing
  # only name/description) must never reshuffle the task's position.
  #
  # spec: task-detail move mechanism, design.md decision #4 "Column move" —
  # the lookup goes through `resolve_task_target_column!`, scoped through
  # `@task.board.columns` (NOT `current_user.columns`), so a crafted
  # `column_id` belonging to a DIFFERENT board — even one the current user
  # also owns — raises `ActiveRecord::RecordNotFound` (404 via
  # `ApplicationController#render_not_found`) instead of silently moving
  # the task cross-board.
  # The dialog also sends the column it was rendered with (`column_was`): an
  # unchanged choice never undoes a move made since (F4).
  def move_to_selected_column
    column_id = task_update_params[:column_id]
    return if column_id.blank? || column_id == params[:column_was]

    target_column = resolve_task_target_column!(column_id)
    return if target_column.id == @task.column_id

    @task.column = target_column
    @task.position = nil
  end

  # Shared cross-board move guard for `#move` (drag) and
  # `#move_to_selected_column` (modal Save), scoped through
  # `@task.board.columns` (not `current_user.columns`) — extracted so the
  # guard can never silently drift between the two call sites.
  def resolve_task_target_column!(column_id) = @task.board.columns.find(column_id)

  # Scoped to `current_user.columns` so appending a task to another user's
  # column raises `ActiveRecord::RecordNotFound` (404).
  def set_column
    @column = current_user.columns.find(params.expect(:column_id))
  end

  # Scoped to `current_user.tasks` (denormalized `user_id`, boards-data-model)
  # so opening/editing/deleting another user's task raises
  # `ActiveRecord::RecordNotFound` (404), never leaking cross-user data.
  def set_task
    @task = current_user.tasks.find(params.expect(:id))
  end

  # Full Task Detail modal Save — `DIALOG_PARAMS`, `:column_id` being the
  # non-drag move mechanism (spec: task-detail).
  def task_update_params
    params.expect(task: DIALOG_PARAMS)
  end

  # `@column` (set for `create`) is checked first: a `create` failure can
  # leave `@task` built-but-unsaved with `board`/`user` not yet backfilled
  # (those are assigned in `before_validation`, which a stubbed/raised
  # `save!` never reaches), so `@task.board` alone would be `nil` there.
  def write_failure_redirect_path
    board_path(@column&.board || @task.board)
  end

  # `create` (from the creation dialog), `update` and `destroy` are the
  # frame-scoped write actions here. Re-rendering `@task`'s current in-memory state (edits already
  # `assign_attributes`-applied, just not persisted) means a failed Save
  # doesn't discard what the user typed.
  def render_write_failure_in_frame
    # Tells failed_responses.js to render this 422: it keeps the typed values.
    response.set_header('X-Form-Rerendered', 'true') if action_name.in?(%w[create update])

    case action_name
    when 'create' then render 'tasks/new', locals: { write_failed: true }, status: :unprocessable_content
    when 'update' then render 'tasks/show', locals: { write_failed: true }, status: :unprocessable_content
    when 'destroy' then render_delete_confirmation_write_failure
    else super
    end
  end

  def render_delete_confirmation_write_failure
    render partial: 'delete_confirmations/dialog',
           locals: { name: @task.name, body_copy: PLAIN_DELETE_COPY, destroy_url: task_path(@task),
                     write_failed: true },
           status: :unprocessable_content
  end
end
