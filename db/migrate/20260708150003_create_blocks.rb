# frozen_string_literal: true

class CreateBlocks < ActiveRecord::Migration[8.1]
  def change
    create_table :blocks do |t|
      t.references :note, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.integer :block_type, null: false
      t.integer :position, null: false
      t.jsonb :content, null: false, default: {}

      t.timestamps
    end

    add_index :blocks, %i[note_id position], unique: true
  end
end
