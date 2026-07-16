# frozen_string_literal: true

require 'rails_helper'

# Exercises `Positionable` in isolation against a throwaway parent/child pair
# — Board/Column/Task don't exist yet at this point in WU1 (created later in
# this phase), and Block hasn't been retrofitted onto the concern yet either
# (that's a later REFACTOR task, guarded by Block's own existing spec suite).
# This spec is the RED/GREEN pair for the concern's own generic contract:
# append-only position assignment + uniqueness scoped to a parent
# association, computed as `(parent.children.maximum(:position) || -1) + 1`.
RSpec.describe Positionable, type: :model do
  before do
    ActiveRecord::Base.connection.create_table :positionable_spec_parents, force: true

    ActiveRecord::Base.connection.create_table :positionable_spec_children, force: true do |t|
      t.bigint :positionable_spec_parent_id, null: false
      t.integer :position
    end

    parent_class = Class.new(ApplicationRecord) do
      self.table_name = 'positionable_spec_parents'
      has_many :positionable_spec_children, inverse_of: :positionable_spec_parent
    end
    stub_const('PositionableSpecParent', parent_class)

    child_class = Class.new(ApplicationRecord) do
      self.table_name = 'positionable_spec_children'
      belongs_to :positionable_spec_parent, inverse_of: :positionable_spec_children

      include Positionable

      positioned_within :positionable_spec_parent
    end
    stub_const('PositionableSpecChild', child_class)
  end

  let(:parent) { PositionableSpecParent.create! }

  describe 'append-only position assignment' do
    it 'starts the first child in a parent at position 0' do
      child = PositionableSpecChild.create!(positionable_spec_parent: parent)

      expect(child.position).to eq(0)
    end

    it 'appends a new child at max position + 1 when position is not explicitly set' do
      PositionableSpecChild.create!(positionable_spec_parent: parent)
      PositionableSpecChild.create!(positionable_spec_parent: parent)

      third = PositionableSpecChild.create!(positionable_spec_parent: parent)

      expect(third.position).to eq(2)
    end
  end

  describe 'position uniqueness scoped to parent' do
    it 'is invalid when a duplicate position is set explicitly within the same parent' do
      PositionableSpecChild.create!(positionable_spec_parent: parent, position: 0)
      duplicate = PositionableSpecChild.new(positionable_spec_parent: parent, position: 0)

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:position]).to include('has already been taken')
    end

    it 'allows the same position across different parents' do
      other_parent = PositionableSpecParent.create!
      PositionableSpecChild.create!(positionable_spec_parent: parent, position: 0)
      other_child = PositionableSpecChild.new(positionable_spec_parent: other_parent, position: 0)

      expect(other_child).to be_valid
    end
  end

  # `reposition_scope!(ordered_ids)` — the WU1 reorder primitive (tasks
  # 1.1-1.8, drag-and-drop-reorder design.md "Interfaces / Contracts").
  # Exercised here against the same synthetic parent/child pair used above
  # so the concern's own contract is proven generically before Block gets
  # a same-behavior regression proof (spec 1.9) and Board/Column/Task get
  # it for free (added later).
  describe '#reposition_scope!' do
    let!(:children) do
      Array.new(4) { |i| PositionableSpecChild.create!(positionable_spec_parent: parent, position: i) }
    end

    it 'renumbers a 4-sibling scope to a given (reversed) order' do
      reversed_ids = children.reverse.map(&:id)

      children.first.reposition_scope!(reversed_ids)

      expect(PositionableSpecChild.where(id: reversed_ids[0]).pick(:position)).to eq(0)
      expect(PositionableSpecChild.where(id: reversed_ids[1]).pick(:position)).to eq(1)
      expect(PositionableSpecChild.where(id: reversed_ids[2]).pick(:position)).to eq(2)
      expect(PositionableSpecChild.where(id: reversed_ids[3]).pick(:position)).to eq(3)
    end

    # Collision-avoidance property (drag-and-drop-reorder design.md
    # "Architecture Decisions" #2). A naive single-pass shift
    # (incrementing/decrementing positions in place while iterating) is
    # order-dependent: whether it transiently collides with the unique
    # `(parent_id, position)` index depends on which starting order you
    # feed it. These three starting orders are chosen because they are the
    # ones most likely to expose that bug in a naive implementation:
    # ascending (identity-adjacent), move-to-front, and move-to-back.
    describe 'collision-avoidance under different starting orders' do
      it 'move-to-front: lands on contiguous 0..3 with no transient RecordNotUnique' do
        move_to_front_ids = [children[3].id, children[0].id, children[1].id, children[2].id]

        expect { children.first.reposition_scope!(move_to_front_ids) }.not_to raise_error

        expect(PositionableSpecChild.where(positionable_spec_parent: parent).order(:position).pluck(:id))
          .to eq(move_to_front_ids)
      end

      it 'move-to-back: lands on contiguous 0..3 with no transient RecordNotUnique' do
        move_to_back_ids = [children[1].id, children[2].id, children[3].id, children[0].id]

        expect { children.first.reposition_scope!(move_to_back_ids) }.not_to raise_error

        expect(PositionableSpecChild.where(positionable_spec_parent: parent).order(:position).pluck(:id))
          .to eq(move_to_back_ids)
      end

      it 'full-reverse: lands on contiguous 0..3 with no transient RecordNotUnique' do
        reversed_ids = children.reverse.map(&:id)

        expect { children.first.reposition_scope!(reversed_ids) }.not_to raise_error

        expect(PositionableSpecChild.where(positionable_spec_parent: parent).order(:position).pluck(:id))
          .to eq(reversed_ids)
      end

      it 'follows the exact two-phase pattern: one bulk negative park query, then one UPDATE per sibling' do
        reversed_ids = children.reverse.map(&:id)
        update_statements = []
        subscriber = lambda do |_name, _start, _finish, _id, payload|
          update_statements << payload[:sql] if payload[:sql]&.match?(/\AUPDATE "positionable_spec_children"/)
        end

        ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') do
          children.first.reposition_scope!(reversed_ids)
        end

        expect(update_statements.first).to match(/position = -position - 1/)
        expect(update_statements.size).to eq(1 + reversed_ids.size)
      end
    end

    # Membership-validation guard (drag-and-drop-reorder design.md
    # "Interfaces / Contracts", task 1.5/1.6): `ordered_ids` MUST be
    # exactly the current sibling id set, protecting against a crafted
    # request smuggling in a foreign record's id, or omitting/duplicating
    # an id.
    describe 'membership guard' do
      it 'raises RecordNotFound when ordered_ids is missing one sibling, leaving ALL positions unchanged' do
        partial_ids = children.first(3).map(&:id)
        original_positions = PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position)

        expect { children.first.reposition_scope!(partial_ids) }.to raise_error(ActiveRecord::RecordNotFound)

        expect(PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position))
          .to eq(original_positions)
      end

      it 'raises RecordNotFound when ordered_ids contains a foreign id, leaving ALL positions unchanged' do
        other_parent = PositionableSpecParent.create!
        foreign_child = PositionableSpecChild.create!(positionable_spec_parent: other_parent, position: 0)
        crafted_ids = [children[0].id, children[1].id, children[2].id, foreign_child.id]
        original_positions = PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position)

        expect { children.first.reposition_scope!(crafted_ids) }.to raise_error(ActiveRecord::RecordNotFound)

        expect(PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position))
          .to eq(original_positions)
        expect(foreign_child.reload.position).to eq(0)
      end

      it 'raises RecordNotFound when ordered_ids contains a duplicate id, leaving ALL positions unchanged' do
        duplicated_ids = [children[0].id, children[1].id, children[2].id, children[2].id]
        original_positions = PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position)

        expect { children.first.reposition_scope!(duplicated_ids) }.to raise_error(ActiveRecord::RecordNotFound)

        expect(PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position))
          .to eq(original_positions)
      end

      it 'raises RecordNotFound (not a raw NoMethodError) when ordered_ids is nil, leaving ALL positions unchanged' do
        original_positions = PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position)

        expect { children.first.reposition_scope!(nil) }.to raise_error(ActiveRecord::RecordNotFound)

        expect(PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position))
          .to eq(original_positions)
      end

      it 'logs a warning when rejecting a nil ordered_ids' do
        allow(Log).to receive(:warn)

        begin
          children.first.reposition_scope!(nil)
        rescue ActiveRecord::RecordNotFound
          nil
        end

        expect(Log).to have_received(:warn).with(
          a_string_matching(/reposition_scope! rejected/),
          hash_including(model: 'PositionableSpecChild')
        )
      end

      it 'logs a warning when rejecting a mismatched ordered_ids set' do
        allow(Log).to receive(:warn)
        partial_ids = children.first(3).map(&:id)

        begin
          children.first.reposition_scope!(partial_ids)
        rescue ActiveRecord::RecordNotFound
          nil
        end

        expect(Log).to have_received(:warn).with(
          'reposition_scope! rejected: ordered_ids does not match the current sibling scope',
          hash_including(model: 'PositionableSpecChild')
        )
      end
    end

    # Concurrency + idempotency (drag-and-drop-reorder design.md
    # "Architecture Decisions" #3, tasks 1.7/1.8).
    describe 'locking and idempotency' do
      it 'acquires a row lock (SELECT ... FOR UPDATE) on the sibling scope' do
        reversed_ids = children.reverse.map(&:id)
        select_statements = []
        subscriber = lambda do |_name, _start, _finish, _id, payload|
          select_statements << payload[:sql] if payload[:sql]&.match?(/\ASELECT "positionable_spec_children"/)
        end

        ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') do
          children.first.reposition_scope!(reversed_ids)
        end

        expect(select_statements).to include(a_string_matching(/FOR UPDATE/))
      end

      it 'is idempotent: calling it twice with the same order produces no further diff' do
        reversed_ids = children.reverse.map(&:id)
        children.first.reposition_scope!(reversed_ids)
        first_pass = PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position)

        children.first.reposition_scope!(reversed_ids)
        second_pass = PositionableSpecChild.where(id: children.map(&:id)).order(:id).pluck(:id, :position)

        expect(second_pass).to eq(first_pass)
      end
    end
  end
end
