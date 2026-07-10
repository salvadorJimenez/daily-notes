# frozen_string_literal: true

# Column CRUD (boards-core WU2 create + WU4 rename/delete, spec: board-view
# "Add-column affordance appends a new column", boards-crud). `create`/
# `update` never actually fail validation in practice — `Column#default_name`
# (before_validation) defaults a blank/missing name to "Sin título" before
# the presence check ever runs — so `save!`/`update!` are used directly
# (mirrors BoardsController/FoldersController), with `create`'s build+retry
# split letting a concurrent `RecordNotUnique` on `(board_id, position)`
# retry once instead of losing the write — see `PositionRetryable`; `update`
# never touches `position`, so it doesn't need the retry wrapper. `position`
# is assigned by `Positionable` (append-only, max + 1), not computed here.
# DB-level write failures are still handled by `WriteFailureHandling`,
# redirecting back to the board (not `root_path`) so a failure doesn't
# bounce the user out of the board they were working in. `confirm_delete`
# renders the contents-aware Delete Confirmation Dialog (spec: boards-crud
# "Contents-aware delete confirmation copy"); the real `destroy` cascades to
# Tasks via `dependent: :destroy` (PR1).
class ColumnsController < ApplicationController
  include WriteFailureHandling
  include PositionRetryable
  include DeleteConfirmable

  before_action :set_board, only: [:create]
  before_action :set_column, only: %i[update confirm_delete]
  before_action :set_column_with_tasks, only: [:destroy]

  def create
    @column = @board.columns.build(column_params)
    save_with_position_retry!(@column)

    # `turbo_stream.before` (not `.append`) keeps the "+ Agregar columna"
    # affordance pinned at the end of the row (spec: board-view "Adding a
    # column appends it after existing columns") — see
    # app/views/boards/_add_column.html.erb's stable id. The affordance
    # itself is then replaced with a fresh, blank copy so its inline input
    # resets for the next use (mirrors FoldersController#create's
    # `new-folder-form` replace).
    render turbo_stream: [
      turbo_stream.before('add-column-affordance', partial: 'columns/column', locals: { column: @column }),
      turbo_stream.replace('add-column-affordance', partial: 'boards/add_column', locals: { board: @board })
    ]
  end

  # spec: boards-crud "Renaming a column via context menu" — same
  # inline-input pattern as Folder/Note/Board rename, not frame-scoped.
  def update
    @column.update!(column_params)

    render turbo_stream: turbo_stream.replace(@column, partial: 'columns/column', locals: { column: @column })
  end

  # spec: boards-crud "Contents-aware delete confirmation copy" — an empty
  # Column (0 tasks) gets the plain leaf-item copy; a Column with N >= 1
  # tasks gets the cascade copy naming the exact count.
  def confirm_delete
    render partial: 'delete_confirmations/dialog',
           locals: { name: @column.name, body_copy: column_delete_copy, destroy_url: column_path(@column) }
  end

  # spec: boards-crud "Confirmed delete cascades correctly" — cascade itself
  # is enforced at the model layer (`Column has_many :tasks, dependent:
  # :destroy`, PR1); this action only removes the column and closes the
  # dialog frame.
  def destroy
    @column.destroy!

    render turbo_stream: [
      turbo_stream.remove(@column),
      turbo_stream.update('delete-dialog', '')
    ]
  end

  private

  # Scoped to `current_user.boards` so appending a column to another user's
  # board raises `ActiveRecord::RecordNotFound` (404).
  def set_board
    @board = current_user.boards.find(params.expect(:board_id))
  end

  def set_column
    @column = current_user.columns.find(params.expect(:id))
  end

  # `dependent: :destroy` cascades Column -> Tasks (PR1). Without eager
  # loading, that cascade re-queries `tasks` as ActiveRecord walks the
  # association — Bullet correctly flags this as an N+1 for the confirm/
  # destroy round trip. Preload up front so the cascade destroy walks
  # in-memory data only.
  def set_column_with_tasks
    @column = current_user.columns.includes(:tasks).find(params.expect(:id))
  end

  def column_params
    params.expect(column: [:name])
  end

  def column_delete_copy
    task_count = @column.tasks.count
    return PLAIN_DELETE_COPY if task_count.zero?

    "Esta acción también eliminará sus #{task_count} tareas. No se puede deshacer."
  end

  # `@board` (set for `create`) is used first; `update`/`confirm_delete`/
  # `destroy` don't set `@board`, so fall back to `@column.board`.
  def write_failure_redirect_path
    board_path(@board || @column.board)
  end

  # `update` is not frame-scoped (rename is a plain inline-input PATCH) —
  # `destroy` is the only frame-scoped write action here, its confirm button
  # lives inside `delete_confirmations/_dialog`'s `delete-dialog` frame.
  # Recomputes the same contents-aware copy `confirm_delete` used, since a
  # failed `destroy!` leaves the column (and its tasks) intact.
  def render_write_failure_in_frame
    return super unless action_name == 'destroy'

    render partial: 'delete_confirmations/dialog',
           locals: { name: @column.name, body_copy: column_delete_copy, destroy_url: column_path(@column),
                     write_failed: true },
           status: :unprocessable_content
  end
end
