# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Column, type: :model do
  let(:user) do
    User.create!(
      email: 'column-owner@example.com',
      password: 'super-secret-1',
      password_confirmation: 'super-secret-1'
    )
  end
  # `Board#after_create` seeds 3 starter columns; destroy them so each example
  # starts from a clean slate for its own explicit column creation/position
  # assertions.
  let(:board) do
    b = Board.create!(user: user, name: 'Sprint 1')
    b.columns.destroy_all
    b
  end

  describe 'associations' do
    it 'belongs to a board' do
      expect(described_class.reflect_on_association(:board).macro).to eq(:belongs_to)
    end

    it 'belongs to a user' do
      expect(described_class.reflect_on_association(:user).macro).to eq(:belongs_to)
    end

    it 'has many tasks' do
      expect(described_class.reflect_on_association(:tasks).macro).to eq(:has_many)
    end
  end

  describe 'validations' do
    it 'still declares a presence validator on name (defense-in-depth)' do
      expect(described_class.validators_on(:name)).to include(an_instance_of(ActiveRecord::Validations::PresenceValidator))
    end

    it 'is valid with a name and an owning board' do
      column = described_class.new(board: board, name: 'Backlog')

      expect(column).to be_valid
    end
  end

  describe 'default name' do
    it 'falls back to "Sin título" when created with a blank name' do
      column = described_class.create!(board: board, name: '')

      expect(column.name).to eq('Sin título')
    end

    it 'falls back to "Sin título" when created with no name at all' do
      column = described_class.create!(board: board, name: nil)

      expect(column.name).to eq('Sin título')
    end

    it 'keeps an explicitly typed name untouched' do
      column = described_class.create!(board: board, name: 'Review')

      expect(column.name).to eq('Review')
    end
  end

  describe 'denormalized user_id' do
    it 'backfills user from its board when not explicitly set' do
      column = described_class.create!(board: board, name: 'Inherits owner')

      expect(column.user).to eq(user)
    end
  end

  describe 'position (Positionable, scope: :board)' do
    it 'starts the first column in a board at position 0' do
      column = described_class.create!(board: board, name: 'Only')

      expect(column.position).to eq(0)
    end

    it 'appends a new column at max position + 1 when position is not explicitly set' do
      described_class.create!(board: board, name: 'First')
      described_class.create!(board: board, name: 'Second')

      third = described_class.create!(board: board, name: 'Third')

      expect(third.position).to eq(2)
    end

    it 'is unique within its parent board scope' do
      described_class.create!(board: board, name: 'First', position: 0)
      duplicate = described_class.new(board: board, name: 'Dup', position: 0)

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:position]).to include('has already been taken')
    end

    it 'allows the same position across different boards' do
      other_board = Board.create!(user: user, name: 'Other board')
      other_board.columns.destroy_all
      described_class.create!(board: board, name: 'First', position: 0)
      other_column = described_class.new(board: other_board, name: 'First', position: 0)

      expect(other_column).to be_valid
    end

    # WU1 regression proof (drag-and-drop-reorder tasks.md 1.9): `Positionable`
    # gained `reposition_scope!` alongside its existing append-only
    # `before_validation` — this proves the append-only path is
    # byte-for-byte unchanged even after a `reposition_scope!` call has run
    # on the scope.
    it 'assigns a new column max position + 1 with no gaps after a reorder' do
      first = described_class.create!(board: board, name: 'First')
      second = described_class.create!(board: board, name: 'Second')
      first.reposition_scope!([second.id, first.id])

      third = described_class.create!(board: board, name: 'Third')

      expect(third.position).to eq(2)
    end
  end

  describe 'cascade destroy' do
    it 'destroys its tasks when the column is destroyed' do
      column = described_class.create!(board: board, name: 'Doing')
      column.tasks.create!(name: 'Task one')
      column.tasks.create!(name: 'Task two')
      column.tasks.create!(name: 'Task three')

      expect { column.destroy }.to change(Task, :count).by(-3)
    end
  end
end
