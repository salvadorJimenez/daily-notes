# frozen_string_literal: true

# == Schema Information
#
# Table name: tasks
#
#  id          :bigint           not null, primary key
#  description :text
#  name        :string           not null
#  position    :integer          not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  board_id    :bigint           not null
#  column_id   :bigint           not null
#  user_id     :bigint           not null
#
# Indexes
#
#  index_tasks_on_board_id                (board_id)
#  index_tasks_on_column_id               (column_id)
#  index_tasks_on_column_id_and_position  (column_id,position) UNIQUE
#  index_tasks_on_user_id                 (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (board_id => boards.id)
#  fk_rails_...  (column_id => columns.id)
#  fk_rails_...  (user_id => users.id)
#
# No `status`/`done`/`completed` field by design (spec: boards-data-model
# "Task completion is column-based, not a status field") — completion is a
# user-defined convention derived from which Column a Task currently
# belongs to, not a schema-enforced boolean or enum.
class Task < ApplicationRecord
  include Positionable

  belongs_to :column
  belongs_to :board
  belongs_to :user

  positioned_within :column

  validates :name, presence: true

  before_validation :assign_board_and_user_from_column
  before_validation :default_name

  private

  # spec: boards-data-model "Denormalized board and user scoping on Task" —
  # both are write-once, derived from the owning Column, so authz checks
  # (and the cross-board move guard in a later WU) can scope directly
  # without traversing column -> board -> user.
  def assign_board_and_user_from_column
    self.board ||= column&.board
    self.user ||= column&.user
  end

  def default_name
    self.name = 'Sin título' if name.blank?
  end
end
