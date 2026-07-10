# frozen_string_literal: true

# Fixes two gaps left by `CreateBoards` (20260709090001) that only surfaced
# once `Board` was wired onto `Positionable` (see `Board` model, boards-core
# WU2): a DB-level default of 0 on `position` meant every new `Board#new`
# already had a "present" (non-nil) position before
# `Positionable`'s `before_validation` ever ran, so its `next if
# position.present?` guard always skipped computing the real next position —
# matching Column/Task, which never had this default. The non-unique
# `(user_id, position)` index also meant the DB could never reject a
# concurrent double-insert with `ActiveRecord::RecordNotUnique`, unlike the
# unique index Column/Task both have — required for the position
# race-retry fix (`PositionRetryable`) to ever trigger for Board.
class FixBoardsPositionColumn < ActiveRecord::Migration[8.1]
  def change
    change_column_default :boards, :position, from: 0, to: nil
    remove_index :boards, %i[user_id position]
    add_index :boards, %i[user_id position], unique: true
  end
end
