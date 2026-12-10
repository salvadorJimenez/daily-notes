# frozen_string_literal: true

# notes-sidebar-improvements T6/S6 (decision L3/L12 "Nombre, creación y
# modificación + recuerda tu elección"): per-user note sort order for the
# sidebar's NOTAS tree. Default `created_asc` is today's effective render
# order, so existing users see no behavior change until they pick another
# option in the header's sort popover (PATCH /preferences).
class AddNotesSortToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :notes_sort, :string, null: false, default: 'created_asc'
  end
end
