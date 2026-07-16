# frozen_string_literal: true

# Shared `position` behavior for models ordered within a parent scope
# (`Column` within `Board`, `Task` within `Column`, `Block` within `Note`).
# `positioned_within :parent` wires up:
#
#   - a `position` uniqueness validation scoped to `:"#{parent}_id"`
#   - a `before_validation` that assigns the next position (max + 1) when
#     `position` is not explicitly set, so records default to being
#     appended
#   - `positionable_parent`, a `class_attribute` recording the parent
#     association name so `#reposition_scope!` (below) can resolve the
#     sibling scope without every caller re-deriving it
#
# The sibling collection to scan for the current max position is derived
# from `self.class.model_name.plural` (e.g. `Column.model_name.plural` =>
# `"columns"`), which is expected to match the `has_many` association name
# declared on the parent (`Board#columns`, `Note#blocks`, ...).
module Positionable
  extend ActiveSupport::Concern

  class_methods do
    def positioned_within(parent_association)
      class_attribute :positionable_parent, instance_writer: false, default: parent_association

      validates :position, uniqueness: { scope: :"#{parent_association}_id" }

      before_validation do
        next if position.present?

        parent = public_send(parent_association)
        self.position = parent ? (parent.public_send(self.class.model_name.plural).maximum(:position) || -1) + 1 : 0
      end
    end
  end

  # Renumbers this record's ENTIRE sibling scope (every record sharing the
  # same parent) to `ordered_ids`, authoritatively, inside one transaction.
  # drag-and-drop-reorder design.md "Architecture Decisions" #2 and #3.
  #
  # Concurrency: takes a `SELECT ... FOR UPDATE` row lock on every sibling
  # for the duration of the transaction, serializing concurrent reorders of
  # the same scope. This is a DIFFERENT concern than `PositionRetryable`'s
  # retry-once (that handles a concurrent *append* race creating a single
  # new row; this handles a concurrent *reorder* of N existing rows) —
  # `PositionRetryable` is untouched by this method.
  #
  # Collision safety: naively shifting positions in place while iterating
  # (incrementing/decrementing as you go) can transiently collide with the
  # existing unique `(parent_id, position)` index mid-loop, and whether it
  # collides depends on iteration order. This method instead uses a
  # two-phase renumber that cannot collide, regardless of caller-supplied
  # order:
  #
  #   Phase 1: park EVERY sibling at `-position - 1` in one bulk UPDATE.
  #            This mapping is injective (no two distinct starting
  #            positions map to the same negative value) and lands
  #            entirely in the negative range, which is disjoint from the
  #            all-positive positions every row currently holds — so phase
  #            1 can never collide with itself or with any row's
  #            pre-renumber position.
  #   Phase 2: assign the final positions in `ordered_ids` order, `0..n-1`.
  #            Every row is now parked at a negative position, so the
  #            entire non-negative range is vacant — phase 2 can never
  #            collide either.
  #
  # Membership guard: `ordered_ids` MUST be exactly the current sibling ids
  # (same set, no more, no fewer, no duplicates) — a foreign id, a missing
  # sibling, or a duplicate id raises `ActiveRecord::RecordNotFound` BEFORE
  # any write, so a crafted/partial request can never smuggle in a foreign
  # record or drop a sibling from the scope.
  def reposition_scope!(ordered_ids)
    scope = public_send(self.class.positionable_parent).public_send(self.class.model_name.plural)

    self.class.transaction do
      # `.order(:position)` here (not relying on the including model's
      # `has_many` association order) makes the lock deterministic
      # regardless of whether that association declares its own order —
      # `Board`'s parent association (`User#has_many :boards`) does NOT,
      # unlike Column/Task/Block's parents.
      locked = scope.order(:position).lock.to_a # SELECT ... FOR UPDATE on the whole sibling scope
      validate_reposition_membership!(ordered_ids, locked)
      renumber_scope_in_two_phases!(scope, ordered_ids)
    end
  end

  private

  def validate_reposition_membership!(ordered_ids, locked)
    reject_blank_reposition_ids!(ordered_ids)

    requested_ids = ordered_ids.map(&:to_i).sort
    actual_ids = locked.map(&:id).sort
    return if requested_ids == actual_ids

    Log.warn('reposition_scope! rejected: ordered_ids does not match the current sibling scope',
             model: self.class.name, requested_ids: requested_ids, actual_ids: actual_ids)
    raise ActiveRecord::RecordNotFound, "#{self.class.name} reposition ordered_ids does not match its sibling scope"
  end

  def reject_blank_reposition_ids!(ordered_ids)
    return if ordered_ids.present?

    Log.warn('reposition_scope! rejected: ordered_ids is missing or blank',
             model: self.class.name, requested_ids: ordered_ids)
    raise ActiveRecord::RecordNotFound, "#{self.class.name} reposition ordered_ids is missing or blank"
  end

  # rubocop:disable Rails/SkipsModelValidations -- intentional: the collision-free
  # two-phase renumber needs raw bulk/targeted UPDATEs, not per-record
  # validation-triggering saves (which would re-run the append-only
  # `before_validation` and defeat the caller-supplied order).
  def renumber_scope_in_two_phases!(scope, ordered_ids)
    scope.update_all('position = -position - 1') # phase 1: park into a disjoint negative range
    ordered_ids.each_with_index do |id, index|
      scope.where(id: id).update_all(position: index) # phase 2: final 0..n-1
    end
  end
  # rubocop:enable Rails/SkipsModelValidations
end
