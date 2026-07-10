# frozen_string_literal: true

# == Schema Information
#
# Table name: columns
#
#  id         :bigint           not null, primary key
#  name       :string           not null
#  position   :integer          not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  board_id   :bigint           not null
#  user_id    :bigint           not null
#
# Indexes
#
#  index_columns_on_board_id               (board_id)
#  index_columns_on_board_id_and_position  (board_id,position) UNIQUE
#  index_columns_on_user_id                (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (board_id => boards.id)
#  fk_rails_...  (user_id => users.id)
#
class Column < ApplicationRecord
  include Positionable

  belongs_to :board
  belongs_to :user

  has_many :tasks, -> { order(:position) }, dependent: :destroy, inverse_of: :column

  positioned_within :board

  validates :name, presence: true

  before_validation :assign_user_from_board
  before_validation :default_name

  private

  # spec: boards-data-model "Denormalized board and user scoping" (Task's
  # equivalent) — Column carries its own denormalized `user_id`, backfilled
  # from its Board, mirroring Note#assign_user_from_folder.
  def assign_user_from_board
    self.user ||= board&.user
  end

  def default_name
    self.name = 'Sin título' if name.blank?
  end
end
