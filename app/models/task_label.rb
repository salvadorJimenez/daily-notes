# frozen_string_literal: true

# == Schema Information
#
# Table name: task_labels
#
#  id         :bigint           not null, primary key
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  label_id   :bigint           not null
#  task_id    :bigint           not null
#
# Indexes
#
#  index_task_labels_on_label_id              (label_id)
#  index_task_labels_on_task_id_and_label_id  (task_id,label_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (label_id => labels.id)
#  fk_rails_...  (task_id => tasks.id)
#
# A label on a card (boards-redesign B5).
class TaskLabel < ApplicationRecord
  belongs_to :task, inverse_of: :task_labels
  belongs_to :label, inverse_of: :task_labels

  validate :label_from_the_task_board

  private

  def label_from_the_task_board
    errors.add(:label, :invalid) if label && task && label.board_id != task.board_id
  end
end
