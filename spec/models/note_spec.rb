# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Note, type: :model do
  let(:user) do
    User.create!(
      email: 'note-owner@example.com',
      password: 'super-secret-1',
      password_confirmation: 'super-secret-1'
    )
  end
  let(:folder) { Folder.create!(user: user, name: 'Personal') }

  describe 'associations' do
    it 'belongs to a folder' do
      expect(described_class.reflect_on_association(:folder).macro).to eq(:belongs_to)
    end

    it 'belongs to a user' do
      expect(described_class.reflect_on_association(:user).macro).to eq(:belongs_to)
    end

    it 'has many blocks' do
      expect(described_class.reflect_on_association(:blocks).macro).to eq(:has_many)
    end
  end

  describe 'validations' do
    # PR5 (notes-crud) introduces `before_validation` defaulting for a blank
    # title — see "default title" below — which supersedes PR1's original
    # "blank title is invalid" behavior (a blank title is no longer
    # reachable through normal create/update flows). The presence validator
    # itself stays as defense-in-depth, asserted at the validator level.
    it 'still declares a presence validator on title (defense-in-depth)' do
      expect(described_class.validators_on(:title)).to include(an_instance_of(ActiveRecord::Validations::PresenceValidator))
    end

    it 'is valid with a title and an owning folder' do
      note = described_class.new(folder: folder, title: 'Grocery list')

      expect(note).to be_valid
    end
  end

  describe 'default title (spec: notes-crud "Inline note creation inside a folder")' do
    it 'falls back to "Sin título" when created with a blank title' do
      note = described_class.create!(folder: folder, title: '')

      expect(note.title).to eq('Sin título')
    end

    it 'falls back to "Sin título" when created with no title at all' do
      note = described_class.create!(folder: folder, title: nil)

      expect(note.title).to eq('Sin título')
    end

    it 'keeps an explicitly typed title untouched' do
      note = described_class.create!(folder: folder, title: 'Plan Q3')

      expect(note.title).to eq('Plan Q3')
    end
  end

  describe 'font_family enum' do
    it 'defaults to sans when not explicitly set' do
      note = described_class.create!(folder: folder, title: 'Untitled')

      expect(note.font_family).to eq('sans')
    end

    it 'accepts serif and mono values' do
      note = described_class.create!(folder: folder, title: 'Serif note', font_family: :serif)

      expect(note.font_family).to eq('serif')
    end

    it 'rejects a font_family value outside the allowed enum' do
      note = described_class.new(folder: folder, title: 'Bad font')

      expect { note.font_family = 'italic' }.to raise_error(ArgumentError)
    end
  end

  describe 'denormalized user_id' do
    it 'backfills user from its folder when not explicitly set' do
      note = described_class.create!(folder: folder, title: 'Inherits owner')

      expect(note.user).to eq(user)
    end
  end

  describe 'cascade destroy' do
    it 'destroys its blocks when the note is destroyed' do
      note = described_class.create!(folder: folder, title: 'With blocks')
      note.blocks.create!(block_type: :paragraph, content: { 'text' => 'one' })
      note.blocks.create!(block_type: :paragraph, content: { 'text' => 'two' })
      note.blocks.create!(block_type: :paragraph, content: { 'text' => 'three' })

      expect { note.destroy }.to change(Block, :count).by(-3)
    end
  end
end
