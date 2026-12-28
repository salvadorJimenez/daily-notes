# frozen_string_literal: true

# == Schema Information
#
# Table name: checklist_items
#
#  id         :bigint           not null, primary key
#  done       :boolean          default(FALSE), not null
#  text       :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  task_id    :bigint           not null
#  user_id    :bigint           not null
#
# Indexes
#
#  index_checklist_items_on_task_id  (task_id)
#  index_checklist_items_on_user_id  (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (task_id => tasks.id)
#  fk_rails_...  (user_id => users.id)
#
# A step of a card's checklist (boards-redesign B6, S4). Items are written
# through their task (`Task#checklist_items_attributes`) and listed in creation
# order.
class ChecklistItem < ApplicationRecord
  TEXT_MAX_LENGTH = 200

  belongs_to :task, inverse_of: :checklist_items
  belongs_to :user

  normalizes :text, with: ->(text) { text.squish }

  validates :text, presence: true, length: { maximum: TEXT_MAX_LENGTH }

  before_validation :assign_user_from_task

  private

  # Only a new item needs it: stored ones would load their user for nothing.
  def assign_user_from_task
    self.user = task&.user if user_id.nil?
  end
end
