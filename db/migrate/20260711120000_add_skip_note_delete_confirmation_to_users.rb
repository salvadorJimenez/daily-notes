# frozen_string_literal: true

# notes-sidebar-improvements T5/S4 ("Cuando elimino una nota ... estaria cool
# que hubiera una opcion para que no me pregunte de nuevo"): per-user
# decision (L3/L10) — notes only, stored in the database so the sidebar's
# server-rendered context menu reflects it, and re-enableable via
# PATCH /preferences. Folders/boards/columns/tasks are unaffected.
class AddSkipNoteDeleteConfirmationToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :skip_note_delete_confirmation, :boolean, default: false, null: false
  end
end
