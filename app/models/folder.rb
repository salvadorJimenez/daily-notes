# frozen_string_literal: true

class Folder < ApplicationRecord
  belongs_to :user

  has_many :notes, -> { order(:position) }, dependent: :destroy, inverse_of: :folder

  validates :name, presence: true
end
