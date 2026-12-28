# frozen_string_literal: true

# == Schema Information
#
# Table name: users
#
#  id                            :bigint           not null, primary key
#  board_view                    :string           default("cards"), not null
#  confirmation_sent_at          :datetime
#  confirmation_token            :string
#  confirmed_at                  :datetime
#  email                         :string           default(""), not null
#  encrypted_password            :string           default(""), not null
#  note_font                     :string           default("sans"), not null
#  note_line_height              :string           default("normal"), not null
#  note_text_size                :string           default("md"), not null
#  note_width                    :string           default("normal"), not null
#  notes_sort                    :string           default("created_asc"), not null
#  remember_created_at           :datetime
#  reset_password_sent_at        :datetime
#  reset_password_token          :string
#  skip_note_delete_confirmation :boolean          default(FALSE), not null
#  unconfirmed_email             :string
#  created_at                    :datetime         not null
#  updated_at                    :datetime         not null
#
# Indexes
#
#  index_users_on_confirmation_token    (confirmation_token) UNIQUE
#  index_users_on_email                 (email) UNIQUE
#  index_users_on_reset_password_token  (reset_password_token) UNIQUE
#
class User < ApplicationRecord
  # notes-sidebar-improvements T6/S6 (decision L3/L12): the saved sidebar
  # note-sort order. `created_asc` is today's effective render order (the
  # Folder association's `order(:position)`, ties by id), so existing users
  # see no change until they pick another option in the sort popover.
  NOTES_SORTS = %w[created_asc created_desc name_asc name_desc updated_desc].freeze

  # visual-improvements V3 (S3, decision L8): the per-user note display
  # preferences behind the sidebar's settings popover, each a discrete
  # step applied server-side as an `html[data-note-*]` attribute
  # (app/views/layouts/application.html.erb) and consumed by
  # note_editor.css custom properties. `note_font` only affects notes
  # whose own `font_family` is sans (serif/mono notes keep their font).
  NOTE_FONTS = %w[sans serif mono].freeze
  NOTE_TEXT_SIZES = %w[sm md lg xl].freeze
  NOTE_LINE_HEIGHTS = %w[compact normal roomy].freeze
  NOTE_WIDTHS = %w[narrow normal wide full].freeze

  # boards-redesign B7 (S7): how every board is shown, cards or grouped list,
  # rendered as `.board-view[data-view]` (boards/show.html.erb).
  BOARD_VIEWS = %w[cards list].freeze

  # Include default devise modules. Others available are:
  # :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable, :confirmable

  validates :notes_sort, inclusion: { in: NOTES_SORTS }
  validates :note_font, inclusion: { in: NOTE_FONTS }
  validates :note_text_size, inclusion: { in: NOTE_TEXT_SIZES }
  validates :note_line_height, inclusion: { in: NOTE_LINE_HEIGHTS }
  validates :note_width, inclusion: { in: NOTE_WIDTHS }
  validates :board_view, inclusion: { in: BOARD_VIEWS }

  has_many :folders, dependent: :destroy
  has_many :notes, dependent: :destroy
  has_many :blocks, dependent: :destroy
  has_many :boards, dependent: :destroy
  has_many :columns, dependent: :destroy
  has_many :tasks, dependent: :destroy
end
