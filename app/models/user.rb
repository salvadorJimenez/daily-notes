# frozen_string_literal: true

# == Schema Information
#
# Table name: users
#
#  id                            :bigint           not null, primary key
#  confirmation_sent_at          :datetime
#  confirmation_token            :string
#  confirmed_at                  :datetime
#  email                         :string           default(""), not null
#  encrypted_password            :string           default(""), not null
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

  # Include default devise modules. Others available are:
  # :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable, :confirmable

  validates :notes_sort, inclusion: { in: NOTES_SORTS }

  has_many :folders, dependent: :destroy
  has_many :notes, dependent: :destroy
  has_many :blocks, dependent: :destroy
  has_many :boards, dependent: :destroy
  has_many :columns, dependent: :destroy
  has_many :tasks, dependent: :destroy
end
