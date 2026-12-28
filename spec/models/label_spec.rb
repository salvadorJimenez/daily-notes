# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B5, specs S3 and S15: color labels, each board with its own.
RSpec.describe Label, type: :model do
  let(:board) { create(:board) }
  let(:column) { board.columns.find_by(name: 'To Do') }
  let(:task) { create(:task, column: column) }

  def build_label(**attributes) = build(:label, board: board, **attributes)

  def assignments = TaskLabel.order(:id).pluck(:task_id, :label_id)

  it 'takes its owner from the board' do
    expect(create(:label, board: board).user).to eq(board.user)
  end

  describe 'the name' do
    [nil, '', '   '].each do |name|
      it "is required (#{name.inspect})" do
        label = build_label(name: name)

        expect(label).not_to be_valid
        expect(label.errors.map(&:message)).to eq(['Escribe un nombre para la etiqueta.'])
      end
    end

    it 'is trimmed and kept on one line' do
      expect(create(:label, board: board, name: "  Muy \n urgente  ").name).to eq('Muy urgente')
    end

    it 'admits 30 characters and no more' do
      expect(build_label(name: 'a' * 30)).to be_valid
      label = build_label(name: 'a' * 31)

      expect(label).not_to be_valid
      expect(label.errors.map(&:message)).to eq(['El nombre admite hasta 30 caracteres.'])
    end

    it 'is unique within its board ignoring case and surrounding spaces' do
      create(:label, board: board, name: 'Ámbito')
      label = build_label(name: ' ámbito ')

      expect(label).not_to be_valid
      expect(label.errors.map(&:message)).to eq(['Ya hay una etiqueta con ese nombre en este tablero.'])
    end

    it 'may repeat on another board' do
      create(:label, board: board, name: 'Urgente')

      expect(build(:label, board: create(:board, user: board.user), name: 'Urgente')).to be_valid
    end

    it 'is also unique ignoring case in the database' do
      create(:label, board: board, name: 'Urgente')

      expect { build_label(name: 'URGENTE', user: board.user).save(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe 'the color' do
    %w[red amber green blue violet gray].each do |color|
      it "may be #{color}" do
        expect(build_label(color: color)).to be_valid
      end
    end

    [nil, '', 'pink', 'Red'].each do |color|
      it "may not be #{color.inspect}" do
        label = build_label(color: color)

        expect(label).not_to be_valid
        expect(label.errors.map(&:message)).to eq(['Elige uno de los colores disponibles.'])
      end
    end
  end

  describe 'assigning to a task' do
    let!(:first) { create(:label, board: board) }
    let!(:second) { create(:label, board: board) }

    it 'saves the chosen labels with the task, new or existing' do
      created = column.tasks.create!(name: 'Nueva', chosen_labels: [first])
      expect(created.reload.labels).to eq([first])

      created.update!(chosen_labels: [second, first])
      expect(created.reload.shown_labels).to eq([first, second])

      created.update!(chosen_labels: [])
      expect(created.reload.labels).to be_empty
    end

    it 'leaves them as they are when none were chosen' do
      task.update!(chosen_labels: [first])

      Task.find(task.id).update!(name: 'Otro')

      expect(task.reload.labels).to eq([first])
    end

    it "rejects another board's label and saves nothing" do
      task.update!(name: 'Antes', chosen_labels: [first])
      foreign = create(:label, board: create(:board, user: board.user))

      expect { task.update!(name: 'Cambiado', chosen_labels: [foreign]) }.to raise_error(ActiveRecord::RecordInvalid)

      expect(Task.find(task.id).name).to eq('Antes')
      expect(assignments).to eq([[task.id, first.id]])
    end

    it 'keeps them when the task moves to another column' do
      task.update!(chosen_labels: [first])

      task.update!(column: board.columns.find_by(name: 'Done'), position: nil)

      expect(task.reload.labels).to eq([first])
    end

    it 'does not assign the same label twice in the database' do
      TaskLabel.create!(task: task, label: first)

      expect { TaskLabel.create!(task: task, label: first) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe 'deleting' do
    let!(:label) { create(:label, board: board) }
    let!(:other) { create(:label, board: board) }

    before { task.update!(chosen_labels: [label, other]) }

    it 'a label removes it from its cards and keeps them' do
      expect { label.destroy! }.not_to change(Task, :count)

      expect(assignments).to eq([[task.id, other.id]])
    end

    it 'a task removes its assignments and keeps the labels' do
      expect { task.destroy! }.not_to change(described_class, :count)

      expect(assignments).to be_empty
    end

    it 'a column removes the assignments of its tasks' do
      expect { column.destroy! }.not_to change(described_class, :count)

      expect(assignments).to be_empty
    end

    it 'a board removes its labels and their assignments' do
      kept = create(:label)

      board.destroy!

      expect(described_class.all).to eq([kept])
      expect(assignments).to be_empty
    end

    it 'the user removes their labels' do
      board.user.destroy!

      expect(described_class.count).to eq(0)
    end
  end
end
