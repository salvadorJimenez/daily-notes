# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Task, type: :model do
  let(:user) do
    User.create!(
      email: 'task-owner@example.com',
      password: 'super-secret-1',
      password_confirmation: 'super-secret-1'
    )
  end
  let(:board) { Board.create!(user: user, name: 'Sprint 1') }
  let(:column) { board.columns.first } # seeded "To Do" column

  describe 'associations' do
    it 'belongs to a column' do
      expect(described_class.reflect_on_association(:column).macro).to eq(:belongs_to)
    end

    it 'belongs to a board' do
      expect(described_class.reflect_on_association(:board).macro).to eq(:belongs_to)
    end

    it 'belongs to a user' do
      expect(described_class.reflect_on_association(:user).macro).to eq(:belongs_to)
    end
  end

  describe 'validations' do
    it 'still declares a presence validator on name (defense-in-depth)' do
      expect(described_class.validators_on(:name)).to include(an_instance_of(ActiveRecord::Validations::PresenceValidator))
    end

    it 'is valid with a name and an owning column' do
      task = described_class.new(column: column, name: 'Write the RFC')

      expect(task).to be_valid
    end
  end

  describe 'default name' do
    it 'falls back to "Sin título" when created with a blank name' do
      task = described_class.create!(column: column, name: '')

      expect(task.name).to eq('Sin título')
    end

    it 'falls back to "Sin título" when created with no name at all' do
      task = described_class.create!(column: column, name: nil)

      expect(task.name).to eq('Sin título')
    end

    it 'keeps an explicitly typed name untouched' do
      task = described_class.create!(column: column, name: 'Ship it')

      expect(task.name).to eq('Ship it')
    end
  end

  describe 'description' do
    it 'is valid with a blank description' do
      task = described_class.new(column: column, name: 'No description', description: '')

      expect(task).to be_valid
    end

    it 'is valid with no description at all' do
      task = described_class.new(column: column, name: 'No description')

      expect(task).to be_valid
    end

    it 'is valid with a present description' do
      task = described_class.new(column: column, name: 'Has description', description: 'Some details')

      expect(task).to be_valid
    end
  end

  describe 'no completion field (spec: boards-data-model "Task completion is column-based, not a status field")' do
    it 'has no status, done, or completed attribute' do
      task = described_class.create!(column: column, name: 'Check schema')

      expect(task.attributes.keys).not_to include('status', 'done', 'completed')
    end
  end

  describe 'denormalized board_id/user_id (spec: boards-data-model "Denormalized board and user scoping on Task")' do
    it 'backfills board_id and user_id from its column when not explicitly set' do
      task = described_class.create!(column: column, name: 'Inherits scoping')

      expect(task.board).to eq(board)
      expect(task.user).to eq(user)
    end
  end

  describe 'position (Positionable, scope: :column)' do
    it 'starts the first task in a column at position 0' do
      task = described_class.create!(column: column, name: 'Only')

      expect(task.position).to eq(0)
    end

    it 'appends a new task at max position + 1 when position is not explicitly set' do
      described_class.create!(column: column, name: 'First')
      described_class.create!(column: column, name: 'Second')

      third = described_class.create!(column: column, name: 'Third')

      expect(third.position).to eq(2)
    end

    it 'is unique within its parent column scope' do
      described_class.create!(column: column, name: 'First', position: 0)
      duplicate = described_class.new(column: column, name: 'Dup', position: 0)

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:position]).to include('has already been taken')
    end

    it 'allows the same position across different columns' do
      other_column = board.columns.second
      described_class.create!(column: column, name: 'First', position: 0)
      other_task = described_class.new(column: other_column, name: 'First', position: 0)

      expect(other_task).to be_valid
    end

    # WU1 regression proof (drag-and-drop-reorder tasks.md 1.9): `Positionable`
    # gained `reposition_scope!` alongside its existing append-only
    # `before_validation` — this proves the append-only path is
    # byte-for-byte unchanged even after a `reposition_scope!` call has run
    # on the scope.
    it 'assigns a new task max position + 1 with no gaps after a reorder' do
      first = described_class.create!(column: column, name: 'First')
      second = described_class.create!(column: column, name: 'Second')
      first.reposition_scope!([second.id, first.id])

      third = described_class.create!(column: column, name: 'Third')

      expect(third.position).to eq(2)
    end
  end

  describe 'due date (boards-redesign B4, S2)' do
    let!(:task) { described_class.create!(column: column, name: 'With date', due_on: Date.new(2026, 12, 22)) }

    it 'is optional' do
      expect(described_class.create!(column: column, name: 'No date').due_on).to be_nil
    end

    it 'stores a date given as a date or as an ISO string' do
      task.update!(due_on: '2027-01-05')

      expect(task.reload.due_on).to eq(Date.new(2027, 1, 5))
    end

    it 'is cleared by a blank value' do
      task.update!(due_on: '')

      expect(task.reload.due_on).to be_nil
    end

    ['2026-02-30', '2026-13-01', '22/12/2026', '2026-12-22x', 'mañana', '0000-01-01'].each do |value|
      it "rejects #{value.inspect}, keeping the stored date" do
        expect(task.update(due_on: value)).to be(false)
        expect(task.errors[:due_on]).to be_present
        expect(task.reload.due_on).to eq(Date.new(2026, 12, 22))
      end
    end
  end
end
