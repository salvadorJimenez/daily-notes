# frozen_string_literal: true

# visual-improvements V3 (S3, decision L8): per-user note display
# preferences — the settings popover in the sidebar footer — as 4
# discrete-step string columns on `users` (same pattern as `notes_sort`).
# Defaults are today's editor rendering (Atkinson sans, 1rem/1.6, 720px),
# so existing users see no change until they pick another option.
class AddNoteDisplayPreferencesToUsers < ActiveRecord::Migration[8.1]
  def change
    change_table :users, bulk: true do |t|
      t.string :note_font, null: false, default: 'sans'
      t.string :note_text_size, null: false, default: 'md'
      t.string :note_line_height, null: false, default: 'normal'
      t.string :note_width, null: false, default: 'normal'
    end
  end
end
