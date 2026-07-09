# frozen_string_literal: true

class CreateNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :notes do |t|
      t.references :folder, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :title, null: false
      t.integer :font_family, null: false, default: 0
      t.integer :position, null: false, default: 0

      t.timestamps
    end

    add_index :notes, %i[folder_id position]
  end
end
