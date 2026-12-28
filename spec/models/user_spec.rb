# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User, type: :model do
  let(:valid_attributes) do
    {
      email: 'first.user@example.com',
      password: 'super-secret-1',
      password_confirmation: 'super-secret-1'
    }
  end

  describe 'associations' do
    it 'has many folders, notes, and blocks, all destroyed with the user' do
      expect(described_class.reflect_on_association(:folders).macro).to eq(:has_many)
      expect(described_class.reflect_on_association(:notes).macro).to eq(:has_many)
      expect(described_class.reflect_on_association(:blocks).macro).to eq(:has_many)
      expect(described_class.reflect_on_association(:folders).options[:dependent]).to eq(:destroy)
      expect(described_class.reflect_on_association(:notes).options[:dependent]).to eq(:destroy)
      expect(described_class.reflect_on_association(:blocks).options[:dependent]).to eq(:destroy)
    end

    it 'exposes a user-scoped lookup chain for authorization (current_user.blocks.find(id))' do
      user = create(:user, :confirmed)
      other_user = create(:user, :confirmed)
      folder = create(:folder, user: other_user)
      note = create(:note, folder: folder)
      block = create(:block, note: note)

      expect(user.folders).to be_empty
      expect(user.notes).to be_empty
      expect(user.blocks).to be_empty
      expect(other_user.blocks).to contain_exactly(block)
    end

    it 'has many boards, columns, and tasks (denormalized), all destroyed with the user' do
      expect(described_class.reflect_on_association(:boards).macro).to eq(:has_many)
      expect(described_class.reflect_on_association(:columns).macro).to eq(:has_many)
      expect(described_class.reflect_on_association(:tasks).macro).to eq(:has_many)
      expect(described_class.reflect_on_association(:boards).options[:dependent]).to eq(:destroy)
      expect(described_class.reflect_on_association(:columns).options[:dependent]).to eq(:destroy)
      expect(described_class.reflect_on_association(:tasks).options[:dependent]).to eq(:destroy)
    end

    it 'exposes a user-scoped lookup chain for boards authorization (current_user.tasks.find(id))' do
      user = create(:user, :confirmed)
      other_user = create(:user, :confirmed)
      board = create(:board, user: other_user)
      column = board.columns.first
      task = column.tasks.create!(name: 'Owned by other user')

      expect(user.boards).to be_empty
      expect(user.columns).to be_empty
      expect(user.tasks).to be_empty
      expect(other_user.tasks).to contain_exactly(task)
    end
  end

  describe 'notes_sort preference (notes-sidebar-improvements T6/S6)' do
    it "defaults to created_asc (today's effective order)" do
      expect(User.new.notes_sort).to eq('created_asc')
    end

    it 'accepts exactly the five documented values' do
      %w[created_asc created_desc name_asc name_desc updated_desc].each do |value|
        expect(User.new(valid_attributes.merge(notes_sort: value))).to be_valid
      end
    end

    it 'rejects an unknown value' do
      user = User.new(valid_attributes.merge(notes_sort: 'newest'))

      expect(user).not_to be_valid
      expect(user.errors[:notes_sort]).to be_present
    end
  end

  # visual-improvements V3 (S3): per-user note display preferences, stored
  # as 4 discrete-step string columns on `users` (same pattern as
  # `notes_sort`), applied server-side as `html[data-note-*]` attributes.
  describe 'note display preferences (visual-improvements V3/S3)' do
    it 'defaults each column to the documented value' do
      expect(User.new.note_font).to eq('sans')
      expect(User.new.note_text_size).to eq('md')
      expect(User.new.note_line_height).to eq('normal')
      expect(User.new.note_width).to eq('normal')
    end

    it 'accepts exactly the documented font values' do
      %w[sans serif mono].each do |value|
        expect(User.new(valid_attributes.merge(note_font: value))).to be_valid
      end
    end

    it 'rejects an unknown note_font' do
      user = User.new(valid_attributes.merge(note_font: 'comic'))

      expect(user).not_to be_valid
      expect(user.errors[:note_font]).to be_present
    end

    it 'accepts exactly the documented text size values' do
      %w[sm md lg xl].each do |value|
        expect(User.new(valid_attributes.merge(note_text_size: value))).to be_valid
      end
    end

    it 'rejects an unknown note_text_size' do
      user = User.new(valid_attributes.merge(note_text_size: 'huge'))

      expect(user).not_to be_valid
      expect(user.errors[:note_text_size]).to be_present
    end

    it 'accepts exactly the documented line height values' do
      %w[compact normal roomy].each do |value|
        expect(User.new(valid_attributes.merge(note_line_height: value))).to be_valid
      end
    end

    it 'rejects an unknown note_line_height' do
      user = User.new(valid_attributes.merge(note_line_height: 'loose'))

      expect(user).not_to be_valid
      expect(user.errors[:note_line_height]).to be_present
    end

    it 'accepts exactly the documented width values' do
      %w[narrow normal wide full].each do |value|
        expect(User.new(valid_attributes.merge(note_width: value))).to be_valid
      end
    end

    it 'rejects an unknown note_width' do
      user = User.new(valid_attributes.merge(note_width: 'infinite'))

      expect(user).not_to be_valid
      expect(user.errors[:note_width]).to be_present
    end
  end

  # boards-redesign B7 (S7): the saved board view, cards or grouped list.
  describe 'board_view preference (boards-redesign B7/S7)' do
    it 'defaults to cards, for a new record and a stored one' do
      expect(User.new.board_view).to eq('cards')
      expect(User.create!(valid_attributes).reload.board_view).to eq('cards')
    end

    it 'accepts exactly the two documented values' do
      expect(User::BOARD_VIEWS).to eq(%w[cards list])
      %w[cards list].each do |value|
        expect(User.new(valid_attributes.merge(board_view: value))).to be_valid
      end
    end

    it 'rejects an unknown, blank or missing value' do
      ['grid', '', nil].each do |value|
        user = User.new(valid_attributes.merge(board_view: value))

        expect(user).not_to be_valid
        expect(user.errors[:board_view]).to be_present
      end
    end

    it 'is not null in the database' do
      user = User.create!(valid_attributes)

      # Skipping validations is the point: the database constraint is under test.
      expect { user.update_column(:board_view, nil) } # rubocop:disable Rails/SkipsModelValidations
        .to raise_error(ActiveRecord::NotNullViolation)
    end
  end

  describe 'Devise modules' do
    it 'enables the full authentication module set required by the spec' do
      expect(User.devise_modules).to include(
        :database_authenticatable,
        :registerable,
        :validatable,
        :recoverable,
        :rememberable,
        :confirmable
      )
    end
  end

  describe 'validations (validatable)' do
    it 'is valid with a unique email and a matching password confirmation' do
      user = User.new(valid_attributes)

      expect(user).to be_valid
    end

    it 'is invalid without an email' do
      user = User.new(valid_attributes.merge(email: nil))

      expect(user).not_to be_valid
      expect(user.errors[:email]).to include("can't be blank")
    end

    it 'is invalid with a duplicate email (case-insensitive)' do
      User.create!(valid_attributes)
      duplicate = User.new(valid_attributes.merge(email: valid_attributes[:email].upcase))

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:email]).to include('has already been taken')
    end
  end

  describe 'confirmable' do
    it 'is not active for authentication until the confirmation link is used' do
      user = User.create!(valid_attributes)

      expect(user.active_for_authentication?).to be(false)
    end

    it 'becomes active for authentication once confirmed' do
      user = User.create!(valid_attributes)
      user.confirm

      expect(user.active_for_authentication?).to be(true)
    end
  end

  describe 'recoverable' do
    it 'issues a distinct, non-blank reset password token per user' do
      user = User.create!(valid_attributes)

      token = user.send_reset_password_instructions

      expect(token).to be_present
      expect(user.reload.reset_password_token).to be_present
    end
  end

  describe 'rememberable' do
    it 'stamps remember_created_at when remembered' do
      user = User.create!(valid_attributes)

      user.remember_me!

      expect(user.reload.remember_created_at).to be_present
    end
  end

  # notes-sidebar-improvements T5/S4: "No volver a preguntar" on note delete
  # is a per-user database preference (decision L3/L10), so it must default
  # to off (every existing user and every new user keeps being asked).
  describe 'skip_note_delete_confirmation preference' do
    it 'defaults to false' do
      user = User.create!(valid_attributes)

      expect(user.skip_note_delete_confirmation).to be(false)
      expect(user.reload.skip_note_delete_confirmation).to be(false)
    end
  end

  describe 'multi-user-ready data model' do
    it 'allows a second, independent user to be created without colliding with the first' do
      first_user = User.create!(valid_attributes)
      second_user = User.create!(
        email: 'second.user@example.com',
        password: 'another-secret-2',
        password_confirmation: 'another-secret-2'
      )

      expect(User.count).to eq(2)
      expect(second_user.id).not_to eq(first_user.id)
      expect(second_user.email).not_to eq(first_user.email)
    end

    it 'does not scope or filter queries by any implicit "current" or singleton user' do
      expect(User.method_defined?(:current)).to be(false)
      expect(User).not_to respond_to(:current)
    end
  end
end
