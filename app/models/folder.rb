# frozen_string_literal: true

# == Schema Information
#
# Table name: folders
#
#  id         :bigint           not null, primary key
#  name       :string           not null
#  position   :integer          default(0), not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  user_id    :bigint           not null
#
# Indexes
#
#  index_folders_on_user_id               (user_id)
#  index_folders_on_user_id_and_position  (user_id,position)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id)
#
class Folder < ApplicationRecord
  belongs_to :user

  has_many :notes, -> { order(:position) }, dependent: :destroy, inverse_of: :folder

  validates :name, presence: true

  before_validation :default_name

  private

  # spec: notes-crud "Creating a folder with an empty name falls back" — an
  # empty/blank typed name defaults to "Sin título" instead of failing
  # presence validation, matching the inline-create UX (Enter with nothing
  # typed still creates a folder).
  def default_name
    self.name = 'Sin título' if name.blank?
  end
end
