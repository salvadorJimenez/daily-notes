# frozen_string_literal: true

# Board CRUD (boards-core WU2, spec: board-view, boards-crud "Inline board
# creation"). `create` never actually fails validation in practice —
# `Board#default_name` (before_validation) defaults a blank/missing name to
# "Tablero sin título" before the presence check ever runs — so `save!` (via
# `PositionRetryable#save_with_position_retry!`) is used directly, with no
# validation-error branch (mirrors FoldersController/NotesController). The
# build+retry split (rather than a plain `create!`) lets a concurrent
# `RecordNotUnique` on `Board`'s own `(user_id, position)` index retry once
# instead of losing the write — see `PositionRetryable`. DB-level write
# failures are still handled by `WriteFailureHandling`.
class BoardsController < ApplicationController
  include WriteFailureHandling
  include PositionRetryable

  # spec: board-view "Columns render left-to-right in position order",
  # "Task cards render in position order within their column" — the nested
  # Board->Columns->Tasks render walks every Column's Tasks, so eager-load
  # both levels up front (Bullet raises on the N+1 otherwise, see
  # config/environments/test.rb). Scoped to `current_user.boards` so
  # requesting another user's board raises `ActiveRecord::RecordNotFound`
  # (404, see ApplicationController#render_not_found).
  def show
    @board = current_user.boards.includes(columns: :tasks).find(params.expect(:id))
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

  private

  def board_params
    params.expect(board: [:name])
  end
end
