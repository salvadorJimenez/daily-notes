# Reorder Persistence Specification

## Purpose

Defines the shared server-persistence contract for the drag-reorder surfaces
(column-reorder, task-reorder): how a drop is persisted, the atomicity
guarantee across the affected sibling scope, and how the UI reflects success
or failure — including reuse of the existing frame-scoped write-failure
pattern so a reorder failure cannot be silently swallowed.

Block reorder was REMOVED by the continuous editor
(odd/tasks/continuous-editor.md, T7b/S5): the note's blocks are no longer
reorderable (see `block-reorder`). The contract below applies unchanged to
the remaining surfaces.

## Requirements

### Requirement: A drop persists via a server request

Dropping a dragged Column or Task at a new position MUST issue a request to
the server (Turbo Stream or JSON) carrying the new position (and, for
cross-column Task moves, the destination Column) before the reorder is
considered final.

#### Scenario: Dropping an item issues a persistence request

- GIVEN a user drags a Column/Task to a new position and releases it
- WHEN the drop completes
- THEN a request is sent to the server carrying the new position

### Requirement: Reorder is atomic across the affected sibling scope

A reorder MUST update every affected sibling's position as a single atomic
operation. If any part of the renumber fails (validation, DB error,
concurrent conflicting reorder), NONE of the affected siblings' positions
MUST change — partial writes that leave duplicate or gapped positions
within a scope are a hard failure, not an acceptable degraded state, given
the existing unique `(parent_id, position)` index.

#### Scenario: A mid-renumber failure leaves siblings unchanged

- GIVEN a Column with 4 Tasks about to be renumbered by a reorder
- WHEN the renumber fails partway through (e.g. a DB error on one row)
- THEN all 4 Tasks retain their pre-reorder positions
- AND no two Tasks in the Column share a position

#### Scenario: A concurrent conflicting reorder does not corrupt state

- GIVEN two reorder requests for the same sibling scope arrive concurrently
- WHEN both attempt to renumber overlapping siblings
- THEN the sibling scope ends in one valid, contiguous, duplicate-free state
  reflecting exactly one of the two reorders (not a mix of both)

### Requirement: The UI reflects confirmed order or reverts on failure

Because the drag library moves the dragged element in the DOM optimistically
before the server confirms, the UI MUST reconcile with the server outcome:
on success, the new order MUST remain as shown; on failure, the UI MUST
revert the dragged item to its pre-drag position rather than leaving an
order the server rejected.

#### Scenario: Successful reorder keeps the optimistic order

- GIVEN a drag-and-drop reorder that the server accepts
- WHEN the server response confirms the new order
- THEN the UI keeps the item at its dropped position

#### Scenario: Failed reorder reverts the dragged item

- GIVEN a drag-and-drop reorder that the server rejects
- WHEN the failure response is received
- THEN the UI moves the dragged item back to its pre-drag position

### Requirement: A failed reorder gives visible user feedback, never silent

A reorder that fails server-side (concurrent conflicting reorder, or a
validation/DB failure) MUST leave the data in a consistent state (per the
atomicity requirement above) AND MUST surface visible feedback to the user
— it MUST NOT fail silently. This MUST be consistent with the existing
frame-scoped write-failure pattern (`WriteFailureHandling`'s
`turbo_frame_request?` check) already established to prevent a Turbo Frame
request from reporting false success on a failed write; a reorder response
delivered inside a Turbo Frame/Stream context MUST NOT repeat that failure
class.

#### Scenario: A failed reorder shows a visible error, not a silent no-op

- GIVEN a drag-and-drop reorder request that fails server-side
- WHEN the failure response reaches the client
- THEN the user sees a visible error indication
- AND the affected item's DOM position reverts (per the UI-reversion
  requirement above)
