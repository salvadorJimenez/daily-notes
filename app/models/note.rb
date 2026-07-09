# frozen_string_literal: true

# == Schema Information
#
# Table name: notes
#
#  id          :bigint           not null, primary key
#  font_family :integer          default("sans"), not null
#  position    :integer          default(0), not null
#  title       :string           not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  folder_id   :bigint           not null
#  user_id     :bigint           not null
#
# Indexes
#
#  index_notes_on_folder_id               (folder_id)
#  index_notes_on_folder_id_and_position  (folder_id,position)
#  index_notes_on_user_id                 (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (folder_id => folders.id)
#  fk_rails_...  (user_id => users.id)
#
class Note < ApplicationRecord
  belongs_to :folder
  belongs_to :user

  has_many :blocks, -> { order(:position) }, dependent: :destroy, inverse_of: :note

  enum :font_family, { sans: 0, serif: 1, mono: 2 }

  validates :title, presence: true

  before_validation :assign_user_from_folder
  before_validation :default_title

  private

  def assign_user_from_folder
    self.user ||= folder&.user
  end

  # spec: notes-crud "Inline note creation inside a folder" — clicking the
  # folder's "+" icon creates a blank note titled "Sin título" (no separate
  # inline text-input step for notes, unlike folders).
  def default_title
    self.title = 'Sin título' if title.blank?
  end
end
