# frozen_string_literal: true

class CreateTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :tasks do |t|
      t.references :column, null: false, foreign_key: true
      t.references :board, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.integer :position, null: false

      t.timestamps
    end

    add_index :tasks, %i[column_id position], unique: true
  end
end
