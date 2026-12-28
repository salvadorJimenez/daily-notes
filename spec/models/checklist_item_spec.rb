# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B6, spec S4: a card's checklist, saved with its task.
RSpec.describe ChecklistItem, type: :model do
  let(:user) { create(:user) }
  let(:board) { create(:board, user: user) }
  let(:column) { board.columns.first }
  let(:task) { create(:task, column: column, name: 'Revisar PR') }

  def add(*texts) = texts.map { |text| create(:checklist_item, task: task, text: text) }
  def stored = ChecklistItem.order(:id).pluck(:text, :done)

  # The nested attributes of a dialog submit: an indexed hash.
  def submit(*rows)
    task.reload.update({ checklist_items_attributes: rows.each_with_index.to_h { |row, i| [i.to_s, row] } })
  end

  describe 'one item' do
    it 'belongs to its task and that task user' do
      item = add('Leer').first

      expect(item).to have_attributes(task_id: task.id, user_id: user.id, done: false)
    end

    it 'is one line with no surrounding space' do
      expect(add("  Leer \n  la intro  ").first.text).to eq('Leer la intro')
    end

    it 'requires a text' do
      expect(task.checklist_items.build(text: '   ')).not_to be_valid
    end

    it 'admits up to 200 characters' do
      expect(task.checklist_items.build(text: 'a' * 200)).to be_valid
      expect(task.checklist_items.build(text: 'a' * 201)).not_to be_valid
    end
  end

  describe "a task's checklist" do
    it 'keeps the order in which the items were added' do
      submit({ text: 'C' }, { text: 'A' })
      first = task.checklist_items.reload.first
      submit({ id: first.id, text: 'Z', done: '1' }, { text: 'B' })

      expect(task.checklist_items.reload.map(&:text)).to eq(%w[Z A B])
    end

    it 'checks, unchecks, renames and removes items' do
      one, two, three = add('Uno', 'Dos', 'Tres')

      submit({ id: one.id, done: '1' }, { id: two.id, text: 'Segundo', done: '1' }, { id: three.id, _destroy: '1' })
      expect(stored).to eq([['Uno', true], ['Segundo', true]])

      submit({ id: one.id, done: '0' })
      expect(stored).to eq([['Uno', false], ['Segundo', true]])
    end

    it 'ignores a blank new item and removes an item left blank' do
      one, = add('Uno', 'Dos')

      expect(submit({ id: one.id, text: '  ' }, { text: '' }, { text: '   ', done: '1' })).to be(true)

      expect(stored).to eq([['Dos', false]])
    end

    it 'rejects a text that is too long, storing nothing' do
      one, = add('Uno')

      saved = task.update(name: 'Otro', checklist_items_attributes: {
                            '0' => { id: one.id, done: '1' }, '1' => { text: 'a' * 201 }
                          })

      expect(saved).to be(false)
      expect(task.reload.name).to eq('Revisar PR')
      expect(stored).to eq([['Uno', false]])
    end

    it 'holds at most 50 items' do
      expect(submit(*Array.new(51) { |i| { text: "n#{i}" } })).to be(false)
      expect(ChecklistItem.count).to eq(0)

      expect(submit(*Array.new(50) { |i| { text: "n#{i}" } })).to be(true)
      expect(ChecklistItem.count).to eq(50)

      expect(submit({ text: 'uno más' })).to be(false)
      expect(ChecklistItem.count).to eq(50)

      first = task.checklist_items.reload.first
      expect(submit({ id: first.id, _destroy: '1' }, { text: 'uno más' })).to be(true)
      expect(ChecklistItem.count).to eq(50)
    end

    it "cannot touch another task's item" do
      foreign = create(:checklist_item, task: create(:task, column: column), text: 'Ajeno')

      expect { submit({ id: foreign.id, text: 'Robado' }) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(foreign.reload.text).to eq('Ajeno')
    end

    it 'reports the progress, and nothing without items' do
      expect(task.checklist_progress).to be_nil

      add('Uno', 'Dos').first.update!(done: true)

      expect(task.reload.checklist_progress).to eq([1, 2])
    end
  end

  describe 'with its task' do
    before { add('Uno', 'Dos') }

    %i[task column board].each do |owner|
      it "is removed when the #{owner} is deleted" do
        record = send(owner)

        expect { record.class.find(record.id).destroy! }.to change(described_class, :count).from(2).to(0)
      end
    end

    it 'stays when the task moves to another column' do
      task.update!(column: board.columns.second, position: nil)

      expect(task.reload.checklist_items.map(&:text)).to eq(%w[Uno Dos])
    end
  end
end
