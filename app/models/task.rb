# frozen_string_literal: true

# == Schema Information
#
# Table name: tasks
#
#  id          :bigint           not null, primary key
#  description :text
#  due_on      :date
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

  has_many :task_labels, dependent: :delete_all, inverse_of: :task
  has_many :labels, through: :task_labels

  # The labels picked in a task dialog (nil: leave them as they are). Assigning
  # `labels=` on a stored task writes at once, so they are written by the save
  # itself, in its transaction.
  attr_accessor :chosen_labels

  # The card's pills, in creation order so none moves when a label is renamed.
  # Pages listing many cards preload `task_labels: :label` (not `:labels`,
  # which Bullet reports as unused when no card has one); a single card reads
  # `labels` in one query.
  def shown_labels
    (task_labels.loaded? ? task_labels.map(&:label) : labels.to_a).sort_by(&:id)
  end

  positioned_within :column

  ISO_DATE = /\A\d{4}-\d{2}-\d{2}\z/

  validates :name, presence: true
  validate :due_on_must_be_a_date

  before_validation :assign_board_and_user_from_column
  before_validation :default_name
  after_save -> { self.labels = chosen_labels }, if: :chosen_labels

  private

  # boards-redesign B4 (S2): the date is optional, but a value that is not one
  # must be rejected. Left to the type cast it would become nil and silently
  # clear the stored date (or be read loosely, like "2026-12-22x").
  def due_on_must_be_a_date
    given = due_on_before_type_cast
    return if given.blank?
    return if due_on&.year&.positive? && (!given.is_a?(String) || given.match?(ISO_DATE))

    errors.add(:due_on, :invalid)
  end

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
