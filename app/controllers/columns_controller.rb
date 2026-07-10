# frozen_string_literal: true

# Column CRUD (boards-core WU2, spec: board-view "Add-column affordance
# appends a new column", boards-crud "Inline column creation"). `create`
# never actually fails validation in practice — `Column#default_name`
# (before_validation) defaults a blank/missing name to "Sin título" before
# the presence check ever runs — so `save!` (via
# `PositionRetryable#save_with_position_retry!`) is used directly (mirrors
# BoardsController/FoldersController), with the build+retry split letting a
# concurrent `RecordNotUnique` on `(board_id, position)` retry once instead
# of losing the write — see `PositionRetryable`. `position` is assigned by
# `Positionable` (append-only, max + 1), not computed here. DB-level write
# failures are still handled by `WriteFailureHandling`, redirecting back to
# the board (not `root_path`) so a failure doesn't bounce the user out of
# the board they were working in.
class ColumnsController < ApplicationController
  include WriteFailureHandling
  include PositionRetryable

  before_action :set_board, only: [:create]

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

  private

  # Scoped to `current_user.boards` so appending a column to another user's
  # board raises `ActiveRecord::RecordNotFound` (404).
  def set_board
    @board = current_user.boards.find(params.expect(:board_id))
  end

  def column_params
    params.expect(column: [:name])
  end

  def write_failure_redirect_path
    board_path(@board)
  end
end
