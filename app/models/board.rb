# frozen_string_literal: true

# == Schema Information
#
# Table name: boards
#
#  id         :bigint           not null, primary key
#  name       :string           not null
#  position   :integer          not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  user_id    :bigint           not null
#
# Indexes
#
#  index_boards_on_user_id               (user_id)
#  index_boards_on_user_id_and_position  (user_id,position) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id)
#
class Board < ApplicationRecord
  include Positionable

  DEFAULT_COLUMN_NAMES = ['To Do', 'In Progress', 'Done'].freeze

  belongs_to :user

  has_many :columns, -> { order(:position) }, dependent: :destroy, inverse_of: :board
  # After the columns: destroying the tasks first removes their assignments.
  has_many :labels, -> { order(:id) }, dependent: :destroy, inverse_of: :board

  positioned_within :user

  validates :name, presence: true

  before_validation :default_name
  after_create :seed_default_columns

  private

  # spec: boards-crud "Creating a board with an empty name falls back" — a
  # distinct fallback from Folder/Column/Task's generic "Sin título" (design
  # doc's schematic sample used "Sin título" for Board too, before the
  # formal boards-crud spec fixed the copy on "Tablero sin título"; the spec
  # is the authoritative acceptance criterion, corrected here).
  def default_name
    self.name = 'Tablero sin título' if name.blank?
  end

  # spec: boards-data-model "Board ownership and column collection" — a new
  # board starts with 3 starter columns the user can rename or empty out;
  # no reordering mechanism, so seeding order determines their positions.
  def seed_default_columns
    DEFAULT_COLUMN_NAMES.each { |column_name| columns.create!(name: column_name) }
  end
end
