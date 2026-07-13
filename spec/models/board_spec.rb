# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Board, type: :model do
  let(:user) do
    User.create!(
      email: 'board-owner@example.com',
      password: 'super-secret-1',
      password_confirmation: 'super-secret-1'
    )
  end

  describe 'associations' do
    it 'belongs to a user' do
      expect(described_class.reflect_on_association(:user).macro).to eq(:belongs_to)
    end

    it 'has many columns' do
      expect(described_class.reflect_on_association(:columns).macro).to eq(:has_many)
    end
  end

  describe 'validations' do
    it 'still declares a presence validator on name (defense-in-depth)' do
      expect(described_class.validators_on(:name)).to include(an_instance_of(ActiveRecord::Validations::PresenceValidator))
    end

    it 'is valid with a name and an owning user' do
      board = described_class.new(user: user, name: 'Sprint Planning')

      expect(board).to be_valid
    end
  end

  describe 'default name' do
    it 'falls back to "Tablero sin título" when created with a blank name' do
      board = described_class.create!(user: user, name: '')

      expect(board.name).to eq('Tablero sin título')
    end

    it 'falls back to "Tablero sin título" when created with no name at all' do
      board = described_class.create!(user: user, name: nil)

      expect(board.name).to eq('Tablero sin título')
    end

    it 'keeps an explicitly typed name untouched' do
      board = described_class.create!(user: user, name: 'Roadmap')

      expect(board.name).to eq('Roadmap')
    end
  end

  describe 'position (Positionable, scope: :user)' do
    it 'starts the first board for a user at position 0' do
      board = described_class.create!(user: user, name: 'Only')

      expect(board.position).to eq(0)
    end

    it 'appends a new board at max position + 1 when position is not explicitly set' do
      described_class.create!(user: user, name: 'First')
      described_class.create!(user: user, name: 'Second')

      third = described_class.create!(user: user, name: 'Third')

      expect(third.position).to eq(2)
    end

    it 'is unique within its parent user scope' do
      described_class.create!(user: user, name: 'First', position: 0)
      duplicate = described_class.new(user: user, name: 'Dup', position: 0)

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:position]).to include('has already been taken')
    end

    it 'allows the same position across different users' do
      other_user = User.create!(
        email: 'other-board-owner@example.com', password: 'super-secret-1', password_confirmation: 'super-secret-1'
      )
      described_class.create!(user: user, name: 'First', position: 0)
      other_board = described_class.new(user: other_user, name: 'First', position: 0)

      expect(other_board).to be_valid
    end

    # WU1 regression proof (drag-and-drop-reorder tasks.md 1.9): `Positionable`
    # gained `reposition_scope!` alongside its existing append-only
    # `before_validation` — this proves the append-only path is
    # byte-for-byte unchanged even after a `reposition_scope!` call has run
    # on the scope. Board itself never calls `reposition_scope!` in product
    # code (design.md decision #5) but gets the method "for free" via the
    # shared concern, so this proves it doesn't regress append-only either.
    it 'assigns a new board max position + 1 with no gaps after a reorder' do
      first = described_class.create!(user: user, name: 'First')
      second = described_class.create!(user: user, name: 'Second')
      first.reposition_scope!([second.id, first.id])

      third = described_class.create!(user: user, name: 'Third')

      expect(third.position).to eq(2)
    end

    # Resilience gap closed post-review (drag-and-drop-reorder WU1): unlike
    # Column/Task/Block, `User#has_many :boards` declares NO
    # `-> { order(:position) }` — Board is the one real case in this codebase
    # where `reposition_scope!`'s row lock (`scope.lock.to_a`) would inherit
    # a non-deterministic sibling order if the primitive didn't add its own
    # explicit `ORDER BY`. Board never calls `reposition_scope!` in product
    # code (design.md decision #5), but the primitive must still be
    # self-sufficient for any future caller.
    it 'locks the sibling scope with a deterministic ORDER BY position, even though User#boards has no order' do
      first = described_class.create!(user: user, name: 'First')
      second = described_class.create!(user: user, name: 'Second')
      select_statements = []
      subscriber = lambda do |_name, _start, _finish, _id, payload|
        select_statements << payload[:sql] if payload[:sql]&.match?(/\ASELECT "boards"/)
      end

      ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') do
        first.reposition_scope!([second.id, first.id])
      end

      expect(select_statements).to include(a_string_matching(/ORDER BY "boards"\."position".*FOR UPDATE/))
    end
  end

  describe 'default columns seed (spec: boards-data-model "Board ownership and column collection")' do
    it 'seeds 3 starter columns named To Do, In Progress, Done in that position order' do
      board = described_class.create!(user: user, name: 'New Board')

      expect(board.columns.order(:position).pluck(:name)).to eq(['To Do', 'In Progress', 'Done'])
    end

    it 'assigns the seeded columns positions 0 through 2' do
      board = described_class.create!(user: user, name: 'New Board')

      expect(board.columns.order(:position).pluck(:position)).to eq([0, 1, 2])
    end
  end

  describe 'cascade destroy' do
    it 'destroys its columns and their tasks when the board is destroyed' do
      board = described_class.create!(user: user, name: 'Work')
      first_column = board.columns.first
      first_column.tasks.create!(name: 'Write spec')
      first_column.tasks.create!(name: 'Write code')

      expect { board.destroy }.to change(Column, :count).by(-3).and change(Task, :count).by(-2)
    end
  end
end
