# frozen_string_literal: true

# Board CRUD (boards-core WU2 create/show + WU4 rename/delete, spec:
# board-view, boards-crud). `create`/`update` never actually fail validation
# in practice — `Board#default_name` (before_validation) defaults a
# blank/missing name to "Tablero sin título" before the presence check ever
# runs — so `save!`/`update!` are used directly, with no validation-error
# branch (mirrors FoldersController/NotesController). The build+retry split
# on `create` (rather than a plain `create!`) lets a concurrent
# `RecordNotUnique` on `Board`'s own `(user_id, position)` index retry once
# instead of losing the write — see `PositionRetryable`; `update` never
# touches `position`, so it doesn't need the retry wrapper. DB-level write
# failures are still handled by `WriteFailureHandling`. `confirm_delete`
# renders the contents-aware Delete Confirmation Dialog (spec: boards-crud
# "Contents-aware delete confirmation copy"); the real `destroy` cascades to
# Columns/Tasks via `dependent: :destroy` (PR1).
class BoardsController < ApplicationController
  include WriteFailureHandling
  include PositionRetryable
  include DeleteConfirmable

  before_action :set_board, only: %i[update confirm_delete]
  before_action :set_board_with_children, only: [:destroy]

  # spec: board-view "Columns render left-to-right in position order",
  # "Task cards render in position order within their column" — the nested
  # Board->Columns->Tasks render walks every Column's Tasks, so eager-load
  # both levels up front (Bullet raises on the N+1 otherwise, see
  # config/environments/test.rb). Scoped to `current_user.boards` so
  # requesting another user's board raises `ActiveRecord::RecordNotFound`
  # (404, see ApplicationController#render_not_found).
  def show
    boards = current_user.boards.includes(columns: { tasks: [{ task_labels: :label }, :checklist_items] })
    @board = boards.find(params.expect(:id))
  end

  # spec: boards-crud "Inline board creation" — seeding the 3 starter
  # columns happens in `Board#seed_default_columns` (after_create, PR1), not
  # here.
  def create
    @board = current_user.boards.build(board_params)
    save_with_position_retry!(@board)

    render turbo_stream: [
      turbo_stream.append('board-list', partial: 'boards/board', locals: { board: @board }),
      turbo_stream.replace('new-board-form', partial: 'boards/new_form')
    ]
  end

  # spec: boards-crud "Renaming a board via context menu" — same inline-input
  # pattern as Folder/Note/Column rename, not frame-scoped (mirrors
  # FoldersController#update). The heading and tab title of the board, if it is
  # the open one, follow the name (odd/tasks/data-loss-audit.md H2).
  def update
    @board.update!(board_params)

    name = ERB::Util.html_escape(@board.name)
    title = "head:has(> meta[name='title-of'][content='#{helpers.dom_id(@board)}']) > title"

    render turbo_stream: [
      turbo_stream.replace(@board, partial: 'boards/board', locals: { board: @board }),
      turbo_stream.update(helpers.dom_id(@board, :heading), name),
      turbo_stream.action_all(:update, title, name)
    ]
  end

  # spec: boards-crud "Contents-aware delete confirmation copy" — a Board's
  # count is TASKS summed across ALL its Columns (not column count, per
  # spec.md's explicit confirmation against design-brief.md §8). A single
  # aggregate COUNT query scoped through `current_user.tasks` (denormalized
  # `board_id`, boards-data-model) avoids an N+1 across columns.
  def confirm_delete
    render partial: 'delete_confirmations/dialog',
           locals: { name: @board.name, body_copy: board_delete_copy, destroy_url: board_path(@board) }
  end

  # spec: boards-crud "Confirming board deletion removes its columns and
  # tasks" — cascade itself is enforced at the model layer (`Board has_many
  # :columns, dependent: :destroy`, `Column has_many :tasks, dependent:
  # :destroy`, PR1); this action removes the sidebar row and closes the dialog
  # frame. The board, if it is the open one, gives way to the empty state (G1).
  def destroy
    @board.destroy!

    render turbo_stream: [
      turbo_stream.remove(@board),
      turbo_stream.update('delete-dialog', ''),
      turbo_stream.replace(helpers.dom_id(@board, :view), partial: 'notes/empty_state')
    ]
  end

  private

  def set_board
    @board = current_user.boards.find(params.expect(:id))
  end

  # `dependent: :destroy` cascades Board -> Columns -> Tasks (PR1). Without
  # eager loading, that cascade re-queries `columns` and then `tasks` per
  # column as ActiveRecord walks the association tree — Bullet correctly
  # flags this as an N+1. Preload both levels up front so the cascade
  # destroy walks in-memory data only (mirrors
  # FoldersController#set_folder_with_children).
  def set_board_with_children
    @board = current_user.boards.includes(columns: :tasks).find(params.expect(:id))
  end

  def board_params
    params.expect(board: [:name])
  end

  def board_delete_copy
    task_count = current_user.tasks.where(board_id: @board.id).count
    cascade_delete_copy(task_count, 'tareas')
  end

  # `update` is not frame-scoped (rename is a plain inline-input PATCH, like
  # Folder/Note/Column rename) — `destroy` is the only frame-scoped write
  # action here, its confirm button lives inside
  # `delete_confirmations/_dialog`'s `delete-dialog` frame. Recomputes the
  # same contents-aware copy `confirm_delete` used, since a failed
  # `destroy!` leaves the board (and its columns/tasks) intact.
  def render_write_failure_in_frame
    return super unless action_name == 'destroy'

    render partial: 'delete_confirmations/dialog',
           locals: { name: @board.name, body_copy: board_delete_copy, destroy_url: board_path(@board),
                     write_failed: true },
           status: :unprocessable_content
  end
end
