# frozen_string_literal: true

# boards-redesign B5 (S3, S15): each board's color labels and the tasks that
# carry them. A label name is unique within its board ignoring case.
class CreateLabels < ActiveRecord::Migration[8.1]
  def change
    create_labels
    create_task_labels
  end

  private

  def create_labels
    create_table :labels do |t|
      t.references :board, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.string :color, null: false

      t.timestamps

      t.index 'board_id, lower(name)', unique: true, name: 'index_labels_on_board_id_and_lower_name'
    end
  end

  def create_task_labels
    create_table :task_labels do |t|
      t.references :task, null: false, foreign_key: true, index: false
      t.references :label, null: false, foreign_key: true

      t.timestamps

      t.index %i[task_id label_id], unique: true
    end
  end
end
