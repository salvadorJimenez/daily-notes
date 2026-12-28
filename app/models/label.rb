# frozen_string_literal: true

# == Schema Information
#
# Table name: labels
#
#  id         :bigint           not null, primary key
#  color      :string           not null
#  name       :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  board_id   :bigint           not null
#  user_id    :bigint           not null
#
# Indexes
#
#  index_labels_on_board_id                 (board_id)
#  index_labels_on_board_id_and_lower_name  (board_id, lower((name)::text)) UNIQUE
#  index_labels_on_user_id                  (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (board_id => boards.id)
#  fk_rails_...  (user_id => users.id)
#
class Label < ApplicationRecord
  # boards-redesign B5 (S3, S15): a board's color label. The colors are the
  # `--color-label-*` tokens of theme.css.
  COLORS = %w[red amber green blue violet gray].freeze
  NAME_MAX_LENGTH = 30

  # What the task dialog shows when a label is rejected.
  NAME_MISSING = 'Escribe un nombre para la etiqueta.'
  NAME_TOO_LONG = "El nombre admite hasta #{NAME_MAX_LENGTH} caracteres.".freeze
  DUPLICATE_NAME = 'Ya hay una etiqueta con ese nombre en este tablero.'
  UNKNOWN_COLOR = 'Elige uno de los colores disponibles.'

  belongs_to :board
  belongs_to :user

  has_many :task_labels, dependent: :delete_all, inverse_of: :label
  has_many :tasks, through: :task_labels

  normalizes :name, with: ->(name) { name.squish }

  validates :name,
            presence: { message: NAME_MISSING },
            length: { maximum: NAME_MAX_LENGTH, message: NAME_TOO_LONG },
            uniqueness: { scope: :board_id, case_sensitive: false, message: DUPLICATE_NAME }
  validates :color, inclusion: { in: COLORS, message: UNKNOWN_COLOR }

  before_validation :assign_user_from_board

  private

  def assign_user_from_board
    self.user ||= board&.user
  end
end
