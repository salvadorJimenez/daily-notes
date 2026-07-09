# frozen_string_literal: true

# Shared delete-confirmation copy (spec: notes-crud "Contents-aware delete
# confirmation copy"). The plain leaf-item copy is identical whether the
# leaf is a Note (always a leaf) or an empty Folder (0 notes) — a single
# shared constant keeps both controllers from drifting if this copy ever
# changes.
module DeleteConfirmable
  extend ActiveSupport::Concern

  PLAIN_DELETE_COPY = 'Esta acción no se puede deshacer.'
end
