# frozen_string_literal: true

# A dialog opened before something was deleted elsewhere still lists it: the
# rest is saved (odd/tasks/data-loss-audit.md D1). Only an id that exists
# nowhere is dropped; one of another task, board or user stays, so the scoped
# lookups answer 404.
module DeletedReferences
  extend ActiveSupport::Concern

  private

  def without_deleted_items(attributes)
    rows = attributes[:checklist_items_attributes]
    return attributes unless rows

    rows = rows.values unless rows.is_a?(Array)
    kept = without_deleted(ChecklistItem, rows.pluck(:id))
    attributes.merge(checklist_items_attributes: rows.select { |row| kept.include?(row[:id]) })
  end

  # `ids` without those that no record of `model` has. Anything that is not an
  # id stays, for the lookup to refuse.
  def without_deleted(model, ids)
    wanted = ids.grep(/\A[1-9]\d*\z/)
    return ids if wanted.empty?

    ids - (wanted - model.where(id: wanted).ids.map(&:to_s))
  end
end
