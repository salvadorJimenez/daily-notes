# frozen_string_literal: true

# odd/tasks/data-loss-audit.md T6: version conflict control for a note's body
# and a card's content. Additive, with defaults.
class AddVersionsToNotesAndTasks < ActiveRecord::Migration[8.1]
  def change
    change_table :notes, bulk: true do |t|
      t.integer :body_version, default: 1, null: false
      t.string :body_editor_session
    end

    change_table :tasks, bulk: true do |t|
      t.integer :edit_version, default: 1, null: false
      t.string :edit_token
    end
  end
end
