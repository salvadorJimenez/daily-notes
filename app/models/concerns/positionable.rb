# frozen_string_literal: true

# Shared append-only `position` behavior for models ordered within a parent
# scope (`Column` within `Board`, `Task` within `Column`, `Block` within
# `Note`). `positioned_within :parent` wires up:
#
#   - a `position` uniqueness validation scoped to `:"#{parent}_id"`
#   - a `before_validation` that assigns the next position (max + 1) when
#     `position` is not explicitly set, so records can only ever be appended
#     — there is no reordering mechanism in scope for this change.
#
# The sibling collection to scan for the current max position is derived
# from `self.class.model_name.plural` (e.g. `Column.model_name.plural` =>
# `"columns"`), which is expected to match the `has_many` association name
# declared on the parent (`Board#columns`, `Note#blocks`, ...).
module Positionable
  extend ActiveSupport::Concern

  class_methods do
    def positioned_within(parent_association)
      validates :position, uniqueness: { scope: :"#{parent_association}_id" }

      before_validation do
        next if position.present?

        parent = public_send(parent_association)
        self.position = parent ? (parent.public_send(self.class.model_name.plural).maximum(:position) || -1) + 1 : 0
      end
    end
  end
end
