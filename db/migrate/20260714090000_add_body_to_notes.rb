# frozen_string_literal: true

# continuous-editor T1/S7+S8: the note's ONE continuous rich-text document,
# stored as Tiptap/ProseMirror JSON (`{"type":"doc","content":[]}`). The
# default is the empty valid document, so every existing note (and every
# note created before the editor exists) already holds a blank document —
# nothing is deleted or transformed: the old `blocks` table and its content
# are untouched and keep rendering below the editor until T5 discards it.
class AddBodyToNotes < ActiveRecord::Migration[8.1]
  def change
    add_column :notes, :body, :jsonb, null: false,
                                      default: { 'type' => 'doc', 'content' => [] }
  end
end
