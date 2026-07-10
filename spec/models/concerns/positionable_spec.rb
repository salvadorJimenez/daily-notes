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
end
