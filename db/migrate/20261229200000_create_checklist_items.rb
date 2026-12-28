# frozen_string_literal: true

# Boards-redesign B6 (S4): a card's checklist items, kept in creation order.
class CreateChecklistItems < ActiveRecord::Migration[8.1]
  def change
    create_table :checklist_items do |t|
      t.references :task, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :text, null: false
      t.boolean :done, null: false, default: false

      t.timestamps
    end
  end
end
