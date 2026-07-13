# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Block, type: :model do
  let(:user) do
    User.create!(
      email: 'block-owner@example.com',
      password: 'super-secret-1',
      password_confirmation: 'super-secret-1'
    )
  end
  let(:folder) { Folder.create!(user: user, name: 'Personal') }
  let(:note) { Note.create!(folder: folder, title: 'With blocks') }

  describe 'associations' do
    it 'belongs to a note' do
      expect(described_class.reflect_on_association(:note).macro).to eq(:belongs_to)
    end

    it 'belongs to a user' do
      expect(described_class.reflect_on_association(:user).macro).to eq(:belongs_to)
    end
  end

  describe 'block_type enum' do
    it 'accepts all five allowed types' do
      %i[paragraph heading checklist bulleted_list table].each do |type|
        block = described_class.new(note: note, block_type: type)

        expect(block.block_type).to eq(type.to_s)
      end
    end

    it 'rejects a block_type value outside the allowed enum' do
      block = described_class.new(note: note)

      expect { block.block_type = 'quote' }.to raise_error(ArgumentError)
    end
  end

  describe 'denormalized user_id' do
    it 'backfills user from its note when not explicitly set' do
      block = described_class.create!(note: note, block_type: :paragraph, content: { 'text' => 'hi' })

      expect(block.user).to eq(user)
    end
  end

  describe 'content shape validation' do
    it 'is invalid when content does not match the shape for its block_type' do
      block = described_class.new(note: note, block_type: :paragraph, content: { 'wrong_key' => 'value' })

      expect(block).not_to be_valid
      expect(block.errors[:content]).to be_present
    end

    it 'is invalid when a table block content is missing rows/columns' do
      block = described_class.new(note: note, block_type: :table, content: { 'cells' => [] })

      expect(block).not_to be_valid
      expect(block.errors[:content]).to be_present
    end

    it 'is valid when content matches the shape for its block_type' do
      block = described_class.new(
        note: note, block_type: :table, content: { 'columns' => %w[A B], 'rows' => [%w[1 2]] }
      )

      expect(block).to be_valid
    end
  end

  describe 'position' do
    it 'is unique within its parent note scope' do
      described_class.create!(note: note, block_type: :paragraph, position: 0, content: { 'text' => 'first' })
      duplicate = described_class.new(note: note, block_type: :paragraph, position: 0, content: { 'text' => 'dup' })

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:position]).to include('has already been taken')
    end

    it 'allows the same position across different notes' do
      other_note = Note.create!(folder: folder, title: 'Another note')
      described_class.create!(note: note, block_type: :paragraph, position: 0, content: { 'text' => 'first' })
      other_block = described_class.new(
        note: other_note, block_type: :paragraph, position: 0, content: { 'text' => 'first' }
      )

      expect(other_block).to be_valid
    end

    it 'appends a new block at max position + 1 when position is not explicitly set' do
      described_class.create!(note: note, block_type: :paragraph, content: { 'text' => 'zero' })
      described_class.create!(note: note, block_type: :paragraph, content: { 'text' => 'one' })

      third = described_class.create!(note: note, block_type: :paragraph, content: { 'text' => 'two' })

      expect(third.position).to eq(2)
    end

    it 'starts the first block in a note at position 0' do
      block = described_class.create!(note: note, block_type: :paragraph, content: { 'text' => 'only' })

      expect(block.position).to eq(0)
    end
  end

  # WU1 regression proof (drag-and-drop-reorder tasks.md 1.9): `Positionable`
  # gained `reposition_scope!` alongside its existing append-only
  # `before_validation` — this proves the append-only path is byte-for-byte
  # unchanged even after a `reposition_scope!` call has run on the scope.
  describe 'append-only creation still works after a reposition_scope! call (WU1 regression)' do
    it 'assigns a new block max position + 1 with no gaps after a reorder' do
      first = described_class.create!(note: note, block_type: :paragraph, content: { 'text' => 'zero' })
      second = described_class.create!(note: note, block_type: :paragraph, content: { 'text' => 'one' })
      first.reposition_scope!([second.id, first.id])

      third = described_class.create!(note: note, block_type: :paragraph, content: { 'text' => 'two' })

      expect(third.position).to eq(2)
    end
  end
end
