# frozen_string_literal: true

# Shared "retry once on concurrent-insert RecordNotUnique" helper for
# controllers creating `Positionable`-backed records (Block/Board/Column/
# Task). Two concurrent creates for the same parent scope can both compute
# the same next `position` (`Positionable`'s `before_validation` reads
# `parent.children.maximum(:position)` without a lock) — the DB's unique
# `(parent_id, position)` index correctly rejects the second insert with
# `ActiveRecord::RecordNotUnique`, which neither `#save` nor `#save!` rescue
# on their own. Retry once with a freshly recomputed position instead of
# silently losing the write (bang callers) or letting it turn into an
# unhandled 500 (non-bang callers). A second collision within the same retry
# is not retried further — vanishingly unlikely for two retries in a row,
# and left as a documented gap rather than an unbounded retry loop or a full
# optimistic-locking redesign (design.md; originally built for
# `BlocksController#create`, extracted here so Board/Column/Task creates get
# the same protection instead of duplicating the rescue/retry logic per
# controller).
module PositionRetryable
  extend ActiveSupport::Concern

  private

  # Bang variant — mirrors `#save!`: raises on validation failure so
  # `WriteFailureHandling`'s `rescue_from` (Board/Column/Task) still handles
  # it; only the `RecordNotUnique` race is rescued and retried here.
  # A savepoint, so that the retry also works inside a caller's transaction,
  # which PostgreSQL would otherwise have aborted.
  def save_with_position_retry!(record, retried: false)
    record.class.transaction(requires_new: true) { record.save! }
  rescue ActiveRecord::RecordNotUnique
    raise if retried

    record.position = nil
    save_with_position_retry!(record, retried: true)
  end

  # Non-bang variant — mirrors `#save`: returns a boolean so callers (e.g.
  # `BlocksController`) can branch on validation failure themselves.
  def save_with_position_retry(record, retried: false)
    record.save
  rescue ActiveRecord::RecordNotUnique
    raise if retried

    record.position = nil
    save_with_position_retry(record, retried: true)
  end
end
