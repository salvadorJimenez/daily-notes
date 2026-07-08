# frozen_string_literal: true

class Note < ApplicationRecord
  belongs_to :folder
  belongs_to :user

  has_many :blocks, -> { order(:position) }, dependent: :destroy, inverse_of: :note

  enum :font_family, { sans: 0, serif: 1, mono: 2 }

  validates :title, presence: true

  before_validation :assign_user_from_folder

  private

  def assign_user_from_folder
    self.user ||= folder&.user
  end
end
