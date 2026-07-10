# frozen_string_literal: true

# Task CRUD (boards-core WU2 create + WU3 task-detail, spec: board-view
# "Inline quick-add for task cards per column", task-detail). `create` is
# the name-only fast path — no `description`, no modal. `show`/`update`/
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
  include PositionRetryable
  include DeleteConfirmable

  before_action :set_column, only: [:create]
  before_action :set_task, only: %i[show update destroy confirm_delete]

  # spec: task-detail "Task Detail modal opens pre-filled", "Column field
  # lists the board's own columns" — `@task.board.columns` (already ordered
  # by `position`, see `Board#columns`) is read directly in the view; no
  # ivar juggling needed beyond `@task` itself.
  def show; end

  def create
    @task = @column.tasks.build(task_params)
    save_with_position_retry!(@task)

    render turbo_stream: [
      turbo_stream.append("column-#{@column.id}-tasks", partial: 'tasks/task', locals: { task: @task }),
      turbo_stream.replace("add-task-#{@column.id}", partial: 'columns/add_task', locals: { column: @column })
    ]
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
  # 4.5/4.6) — see `#task_detail_dialog_close_stream` for how the response
  # tells the two apart.
  def update
    move_to_selected_column
    @task.assign_attributes(task_update_params.except(:column_id))
    save_with_position_retry!(@task)

    render turbo_stream: task_render_streams + task_detail_dialog_close_stream
  end

  # spec: task-detail "Persistent delete link in the modal footer" — a Task
  # is always a leaf (no children of its own), so it always gets the plain
  # copy, mirroring NotesController#confirm_delete.
  def confirm_delete
    render partial: 'delete_confirmations/dialog',
           locals: { name: @task.name, body_copy: PLAIN_DELETE_COPY, destroy_url: task_path(@task) }
  end

  # Closes BOTH the delete-dialog and task-detail-dialog frames — the
  # trigger link lives inside the (still open) task-detail-dialog, so
  # deleting must dismiss the confirmation AND the modal it was opened
  # from, not just the confirmation.
  def destroy
    @task.destroy!

    render turbo_stream: [
      turbo_stream.remove(@task),
      turbo_stream.update('delete-dialog', ''),
      turbo_stream.update('task-detail-dialog', '')
    ]
  end

  private

  # `turbo_stream.replace` swaps a DOM node IN PLACE — it never relocates a
  # node between different parent containers. That is correct for a plain
  # name/description edit (the card must stay exactly where it was in its
  # column's list), but WRONG for a Column move: the card would keep
  # rendering inside its old column's `<ul>` until a full reload. When the
  # column actually changed (`saved_change_to_column_id?`, set by the save
  # just above), remove the card from wherever it is and append it to the
  # END of its new column's list instead — matching `Positionable`'s
  # append-only DB semantics.
  def task_render_streams
    unless @task.saved_change_to_column_id?
      return [turbo_stream.replace(@task, partial: 'tasks/task', locals: { task: @task })]
    end

    [
      turbo_stream.remove(@task),
      turbo_stream.append("column-#{@task.column_id}-tasks", partial: 'tasks/task', locals: { task: @task })
    ]
  end

  # spec: boards-crud "Renaming a task via context menu" — the card's
  # inline-input rename form (`app/views/tasks/_task.html.erb`) posts
  # `task[name]` ONLY, with no `column_id` key in the request at all
  # (distinct from the modal Save form, which always submits a `column_id`
  # value via its `<select>`, even when unchanged). `#update` is shared by
  # both flows; only the full modal Save actually has a `task-detail-dialog`
  # frame open to close — closing it unconditionally would blank out a
  # dialog the card rename never opened in the first place.
  def task_detail_dialog_close_stream
    return [] unless task_update_params.key?(:column_id)

    [turbo_stream.update('task-detail-dialog', '')]
  end

  # Only reassigns `@task.column` (and nils `position` so `Positionable`
  # re-appends it at the end of the target column) when the selected column
  # actually differs from the task's current one — a no-op Save (editing
  # only name/description) must never reshuffle the task's position.
  #
  # spec: task-detail move mechanism, design.md decision #4 "Column move" —
  # the lookup is scoped through `@task.board.columns` (NOT
  # `current_user.columns`), so a crafted `column_id` belonging to a
  # DIFFERENT board — even one the current user also owns — raises
  # `ActiveRecord::RecordNotFound` (404 via
  # `ApplicationController#render_not_found`) instead of silently moving
  # the task cross-board.
  def move_to_selected_column
    return if task_update_params[:column_id].blank?

    target_column = @task.board.columns.find(task_update_params[:column_id])
    return if target_column.id == @task.column_id

    @task.column = target_column
    @task.position = nil
  end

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

  # `:name` only — `description` stays blank, per the quick-add fast path.
  def task_params
    params.expect(task: [:name])
  end

  # Full Task Detail modal Save — `:name`, `:description`, and `:column_id`
  # (the non-drag move mechanism, spec: task-detail).
  def task_update_params
    params.expect(task: %i[name description column_id])
  end

  # `@column` (set for `create`) is checked first: a `create` failure can
  # leave `@task` built-but-unsaved with `board`/`user` not yet backfilled
  # (those are assigned in `before_validation`, which a stubbed/raised
  # `save!` never reaches), so `@task.board` alone would be `nil` there.
  def write_failure_redirect_path
    board_path(@column&.board || @task.board)
  end

  # `update`/`destroy` are the only frame-scoped write actions here (`show`
  # loads the form into `task-detail-dialog`; `confirm_delete` loads the
  # confirmation into `delete-dialog`) — `create`'s quick-add form is not
  # frame-wrapped, so it never reaches this method (see
  # WriteFailureHandling#handle_write_failure's `turbo_frame_request?`
  # branch). Re-rendering `@task`'s current in-memory state (edits already
  # `assign_attributes`-applied, just not persisted) means a failed Save
  # doesn't discard what the user typed.
  def render_write_failure_in_frame
    case action_name
    when 'update' then render_task_detail_write_failure
    when 'destroy' then render_delete_confirmation_write_failure
    else super
    end
  end

  def render_task_detail_write_failure
    render 'tasks/show', locals: { write_failed: true }, status: :unprocessable_content
  end

  def render_delete_confirmation_write_failure
    render partial: 'delete_confirmations/dialog',
           locals: { name: @task.name, body_copy: PLAIN_DELETE_COPY, destroy_url: task_path(@task),
                     write_failed: true },
           status: :unprocessable_content
  end
end
