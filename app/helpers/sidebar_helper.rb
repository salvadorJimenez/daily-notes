# frozen_string_literal: true

# notes-sidebar-improvements T6/S6 (decision L3/L12 "Nombre, creación y
# modificación + recuerda tu elección"): the sidebar's NOTAS sort. The
# value list itself is `User::NOTES_SORTS` (inclusion-validated on the
# model); this module holds the view concern — the Spanish popover labels
# and the in-memory sort of each folder's ALREADY-PRELOADED notes
# (SidebarNavigable loads `.includes(:notes)`; sorting must not query —
# Bullet raises on any per-folder N+1).
module SidebarHelper
  # Popover options in display order, one button_to PATCH per option
  # (app/views/shared/_sidebar.html.erb NOTAS header).
  NOTES_SORT_OPTIONS = [
    ['created_asc', 'Más antiguas primero'],
    ['created_desc', 'Más recientes primero'],
    ['name_asc', 'Nombre (A-Z)'],
    ['name_desc', 'Nombre (Z-A)'],
    ['updated_desc', 'Última modificación']
  ].freeze

  # Accent- and case-insensitive name key: transliterate + downcase, with
  # the id as tie-break (shared by both name directions).
  NAME_KEY = ->(note) { [I18n.transliterate(note.title).downcase, note.id] }.freeze

  # One [sort key, reverse?] per saved value:
  # - created_asc: today's effective order — the association's
  #   `order(:position)` with the id as tie-break (position is never set
  #   by create, so ties fall back to insertion order).
  # - created_desc / updated_desc: newest first, id-descending tie-break.
  # - name_asc / name_desc: NAME_KEY, id tie-break matching the direction.
  NOTES_SORT_ORDERS = {
    'created_asc' => [->(note) { [note.position, note.id] }, false],
    'created_desc' => [->(note) { [note.created_at, note.id] }, true],
    'name_asc' => [NAME_KEY, false],
    'name_desc' => [NAME_KEY, true],
    'updated_desc' => [->(note) { [note.updated_at, note.id] }, true]
  }.freeze

  # Sorts a folder's notes IN MEMORY according to the current user's saved
  # `notes_sort` (unknown values keep the association's own order).
  def sorted_notes(folder)
    notes = folder.notes.to_a
    key, reverse = NOTES_SORT_ORDERS[current_user.notes_sort]

    return notes unless key

    notes.sort_by!(&key)
    reverse ? notes.reverse! : notes
  end
end
