# frozen_string_literal: true

# Shared delete-confirmation copy (spec: notes-crud/boards-crud
# "Contents-aware delete confirmation copy"). The plain leaf-item copy is
# identical whether the leaf is a Note (always a leaf), a Task (always a
# leaf), an empty Folder (0 notes), an empty Column (0 tasks), or an empty
# Board (0 tasks summed across columns) — a single shared constant keeps
# every controller from drifting if this copy ever changes.
module DeleteConfirmable
  extend ActiveSupport::Concern

  PLAIN_DELETE_COPY = 'Esta acción no se puede deshacer.'

  # Shared cascade-copy template for resources whose delete confirmation
  # scales with a child count (Folder->notes, Board/Column->tasks). Each
  # controller still computes its own `count` via whatever query avoids an
  # N+1 for its own association shape (e.g. Board's single aggregate
  # `current_user.tasks.where(board_id:).count` vs Column's direct
  # `@column.tasks.count`) — only the string template and the zero-check are
  # shared here.
  def cascade_delete_copy(count, noun)
    return PLAIN_DELETE_COPY if count.zero?

    "Esta acción también eliminará sus #{count} #{noun}. No se puede deshacer."
  end
end
