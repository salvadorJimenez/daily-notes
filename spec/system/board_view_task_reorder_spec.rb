# frozen_string_literal: true

require 'rails_helper'

# WU4 task-reorder-ui (spec: task-reorder, reorder-persistence). Reorder
# LOGIC (renumbering, membership guard, cross-board rejection, transaction
# atomicity) is covered exhaustively at the request-spec level with
# synthetic `ids[]`/`column_id` params (spec/requests/tasks_spec.rb) — per
# design.md's testing strategy, these system specs exist ONLY to prove
# `sortable_controller.js` (built WU2, extended here with generic
# cross-list support, spec: task-reorder "Tasks are drag-movable across
# columns")/SortableJS wiring itself: a within-column drag fires the
# `#reorder` PATCH, a cross-column drag into an ADJACENT column of the SAME
# board fires the `#move` PATCH, and a stubbed server-side failure on
# either reverts the drag and shows the error banner — not re-testing the
# logic.
#
# Within-column AND cross-column drags both reuse
# `spec/support/native_drag_helper.rb`'s `native_drag` — see that file's
# header comment for the full rationale. In short: `sortable_controller.js`
# mounts SortableJS with `forceFallback: false` (native HTML5 drag), which
# is what actually resolved the nested-Sortable regression this PR
# originally introduced (a task-level Sortable mounted nested inside each
# column broke the column-level Sortable's own `end` event under
# `forceFallback: true`'s fallback code path — native mode does not share
# that code path and does not reproduce the bug). Capybara's Actions API
# cannot reliably drive native HTML5 drag in headless Chrome (even trusted
# synthetic input does not trigger the browser's own drag-session
# recognition — verified empirically), so `native_drag` drives it via
# synthetic `PointerEvent`/`DragEvent` dispatch instead — SortableJS's
# listeners never check `event.isTrusted`. Cross-column drags need no
# special handling beyond a normal `native_drag` call: native mode's
# `dragover` handling has no cross-list polling loop (unlike
# `forceFallback` mode's `_emulateDragOver`), so a single `dragover` at the
# destination's coordinates is enough to cross into a different mounted
# Sortable instance — this is genuinely SIMPLER than the hybrid
# Actions-API + raw-CDP-mousemove-stream approach it replaces.
RSpec.describe 'Board View task reorder and cross-column move (drag-and-drop)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done at 0/1/2
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task_a) { create(:task, column: todo, name: 'A') }
  let!(:task_b) { create(:task, column: todo, name: 'B') }
  let!(:task_z) { create(:task, column: in_progress, name: 'Z') }

  before do
    driven_by(:selenium_chrome_headless)
    # `native_drag` (spec/support/native_drag_helper.rb) computes drop
    # coordinates from `getBoundingClientRect()`, which is viewport-relative
    # with no auto-scroll — the window must be wide enough that every column
    # in these specs is already on-screen without needing a `.board-view`
    # horizontal scroll.
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  it 'dragging a task within its column fires the reorder PATCH and the new order persists on reload' do
    visit board_path(board)

    drag_task(task_b, before: task_a)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])

    visit board_path(board)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])
  end

  # Exact drop POSITION within the destination (e.g. "before" vs "after" a
  # specific card) is already covered exhaustively at the request-spec
  # level with synthetic `ids[]` (spec/requests/tasks_spec.rb's
  # `PATCH /tasks/:id/move` describe block) — this system spec only needs
  # to prove the SortableJS wiring fires the real cross-column `#move`
  # request and both columns end up valid; a real drag onto Z's card
  # deterministically appends after it (not before) in this driver/gesture
  # combination, which is what's asserted here.
  it 'dragging a task into an adjacent column of the same board fires the move PATCH and persists on reload' do
    visit board_path(board)

    drag_task_across_columns(task_a, before: task_z)

    expect(task_ids_in(in_progress)).to eq([task_z.id, task_a.id])
    expect(task_ids_in(todo)).to eq([task_b.id])

    visit board_path(board)

    expect(task_ids_in(in_progress)).to eq([task_z.id, task_a.id])
    expect(task_ids_in(todo)).to eq([task_b.id])
  end

  it 'reverts a within-column drag and shows the error banner on a stubbed reorder failure' do
    allow_any_instance_of(Task).to receive(:reposition_scope!)
      .and_raise(ActiveRecord::RecordNotFound, 'stub: reorder rejected')

    visit board_path(board)

    drag_task(task_b, before: task_a)

    expect(page).to have_selector('.sortable-error', text: 'No se pudo mover la tarea', visible: true)
    expect(task_ids_in(todo)).to eq([task_a.id, task_b.id])
  end

  it 'reverts a cross-column drag and shows the error banner on a stubbed move failure' do
    allow_any_instance_of(Task).to receive(:reposition_scope!)
      .and_raise(ActiveRecord::RecordNotFound, 'stub: move rejected')

    visit board_path(board)

    drag_task_across_columns(task_a, before: task_z)

    expect(page).to have_selector('.sortable-error', text: 'No se pudo mover la tarea', visible: true)
    expect(task_ids_in(todo)).to eq([task_a.id, task_b.id])
    expect(task_ids_in(in_progress)).to eq([task_z.id])
  end

  # spec: reorder-persistence "The UI reflects confirmed order or reverts
  # on failure" — `sortable_controller.js#persist` must treat a REJECTED
  # `fetch()` (network-level failure: connection drop, tab losing
  # connectivity mid-drag) the same way as a resolved non-2xx response
  # above: revert the optimistic DOM move and show the same error banner.
  # Stubbing `window.fetch` itself (rather than a server-side model method,
  # like the two failure specs above) is what actually exercises the
  # `catch` branch — a stubbed `reposition_scope!` raise still produces a
  # normally-RESOLVED (just non-2xx) response, which never reaches it.
  it 'reverts a within-column drag and shows the error banner on a network-level fetch failure' do
    visit board_path(board)

    page.execute_script('window.fetch = () => Promise.reject(new TypeError("Failed to fetch"))')

    drag_task(task_b, before: task_a)

    expect(page).to have_selector('.sortable-error', text: 'No se pudo mover la tarea', visible: true)
    expect(task_ids_in(todo)).to eq([task_a.id, task_b.id])
  end

  # Regression: this whole PR's original blocker was a Stimulus
  # disconnect/reconnect interaction bug between a column's own Sortable
  # instance and its NESTED per-column task-level Sortable instance,
  # surfacing only when the column (and everything nested inside it,
  # including that task Sortable) gets physically repositioned in the DOM by
  # a column drag (see `sortable_controller.js`'s class-level comment and
  # `spec/support/native_drag_helper.rb`'s header comment for the full
  # investigation). No other spec proves the nested task Sortable instance
  # survives that column-level disconnect/reconnect cycle and still works
  # afterwards, in the SAME browser session (no reload) — this is exactly
  # the regression this PR spent significant effort fixing, so it needs its
  # own coverage here.
  it 'a task within a column that was just drag-reordered is still draggable, without a reload' do
    visit board_path(board)

    # Dragging FORWARD (an earlier-index source onto a later-index target,
    # `todo` at index 0 onto `in_progress` at index 1) deterministically
    # inserts the dragged column AFTER the target in this driver/gesture
    # combination — mirrors `drag_task_across_columns`'s own asymmetry, see
    # this file's header comment. Relocating `todo` (the column that holds
    # `task_a`/`task_b`) is the point: the task drag below must still work
    # on ITS nested Sortable instance after this physical DOM move.
    drag_column(todo, before: in_progress)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([in_progress.id, todo.id, done.id])

    drag_task(task_b, before: task_a)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])

    visit board_path(board)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])
  end

  # Regression, mirrors the block/column-create fixes
  # `note_editor_reorder_spec.rb`/`board_view_reorder_spec.rb` prove:
  # `TasksController#create` already renders the SAME `tasks/task` partial
  # the initial column render uses (unlike `BlocksController#create`'s
  # original WU2 bug), and the "+ Agregar tarjeta" affordance already lived
  # OUTSIDE the `<ul>` sortable list target before this PR touched anything
  # (unlike "+ Agregar columna"'s WU3 bug) — so there was no untagged-child
  # fix needed here. This proves a task created via the inline affordance is
  # immediately (same session, no reload) both draggable itself AND does not
  # break reordering the rest of its column.
  it 'a task created via the "+ Agregar tarjeta" affordance is immediately draggable and does not break reordering' do
    visit board_path(board)

    find("#add-task-#{todo.id} .add-task__trigger").click
    field = find("#add-task-#{todo.id} .inline-form__input")
    field.set('Revisar PR')
    field.send_keys(:enter)

    expect(page).to have_selector('.task-card__name', text: 'Revisar PR')
    new_task = todo.tasks.order(:position).last

    # boards-redesign B2: whole-card drag — the freshly rendered card is
    # immediately draggable itself (dragged here by its own card), and the
    # drag does not break reordering the rest of its column (the other two
    # cards end up in their original relative order).
    drag_task(new_task, before: task_a)

    expect(task_ids_in(todo)).to eq([new_task.id, task_a.id, task_b.id])

    visit board_path(board)

    expect(task_ids_in(todo)).to eq([new_task.id, task_a.id, task_b.id])
  end

  # ------------------------------------------------------------------
  # boards-redesign S12 (owner: "estaria bien el que pudiera tambien
  # reordenarla verticalmente en la misma columna"): vertical reorder of a
  # card WITHIN its column, driven along a real cursor path — the pointer
  # sweeps over the cards themselves and over the area BELOW the last card
  # (the "+ Agregar tarjeta" zone, outside the `<ul>` list target), exactly
  # where a user releases the mouse. Order is asserted on screen and after
  # a reload.
  # ------------------------------------------------------------------

  it 'dragging the first card to the last place over the target card\'s lower half persists on reload' do
    visit board_path(board)

    source = card(task_a)
    drop_point = element_point(card(task_b).native, width_fraction: 0.5, height_fraction: 0.75) # lower half of B

    native_drag_along_path(source.native, drop_point)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])

    visit board_path(board)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])
  end

  it 'dragging the first card to the last place by dropping BELOW the last card persists on reload' do
    visit board_path(board)

    source = card(task_a)
    # Below B's bottom edge — the "+ Agregar tarjeta" zone a user naturally
    # releases the mouse over when moving a card to the end of its column.
    drop_point = element_point(card(task_b).native, width_fraction: 0.5, height_fraction: 1.6)

    native_drag_along_path(source.native, drop_point)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])

    visit board_path(board)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])
  end

  it 'dragging the last card to the first place over the upper half of the target card persists on reload' do
    visit board_path(board)

    source = card(task_b)
    drop_point = element_point(card(task_a).native, width_fraction: 0.5, height_fraction: 0.25) # upper half of A

    native_drag_along_path(source.native, drop_point)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])

    visit board_path(board)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])
  end

  it 'moves the first card to the last place and back within the same column' do
    visit board_path(board)

    # Move A below B (drop on B's lower half), then back above it. The return
    # trip's drop point is computed AFTER the first drag: B physically moved
    # up one slot, so its pre-drag rect no longer matches what the user sees.
    below_b = element_point(card(task_b).native, width_fraction: 0.5, height_fraction: 0.75)

    native_drag_along_path(card(task_a).native, below_b)
    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])

    above_b = element_point(card(task_b).native, width_fraction: 0.5, height_fraction: 0.25)
    native_drag_along_path(card(task_a).native, above_b)
    expect(task_ids_in(todo)).to eq([task_a.id, task_b.id])

    visit board_path(board)

    expect(task_ids_in(todo)).to eq([task_a.id, task_b.id])
  end

  it 'moves the first card past two cards to the last place of its column' do
    task_c = create(:task, column: todo, name: 'C')
    visit board_path(board)

    expect(task_ids_in(todo)).to eq([task_a.id, task_b.id, task_c.id])

    # Sweep from A down to BELOW the last card — the pointer crosses B's and
    # C's cards along the way, exactly like a real drag to the column's end.
    below_c = element_point(card(task_c).native, width_fraction: 0.5, height_fraction: 1.6)
    native_drag_along_path(card(task_a).native, below_c)

    expect(task_ids_in(todo)).to eq([task_b.id, task_c.id, task_a.id])

    visit board_path(board)

    expect(task_ids_in(todo)).to eq([task_b.id, task_c.id, task_a.id])
  end

  def task_ids_in(column)
    page.all("#column-#{column.id}-tasks .task-card[data-id]").map { |el| el['data-id'].to_i }
  end

  def card(task)
    find(".task-card[data-id='#{task.id}']")
  end

  def drag_task(task, before:)
    # boards-redesign B2: no grip handle on cards — the drag source is the
    # card itself (whole-card drag, spec S5 "Toda la tarjeta").
    source = find(".task-card[data-id='#{task.id}']")
    target = find(".task-card[data-id='#{before.id}']")

    native_drag(source.native, target.native)
  end

  # See the file header comment: cross-column drags use the SAME
  # `native_drag` helper as within-column drags — native HTML5 drag mode
  # needs no special cross-list handling, unlike the `forceFallback`-mode
  # hybrid approach this replaced.
  def drag_task_across_columns(task, before:)
    source = find(".task-card[data-id='#{task.id}']")
    target = find(".task-card[data-id='#{before.id}']")

    native_drag(source.native, target.native)
  end

  # Mirrors `board_view_reorder_spec.rb`'s own `drag_column` — column drags
  # are otherwise out of scope for this file, but the regression spec above
  # needs one to relocate a column before task-dragging within it. Scoped to
  # `.column__header .block-row__handle` (NOT a bare `.column .block-row__handle`,
  # which `board_view_reorder_spec.rb` can use since its columns hold no
  # tasks) because this file's columns DO contain Task cards, which carry
  # their OWN `.block-row__handle` nested inside the same `.column` — an
  # unscoped selector would match both and raise an ambiguous-match error.
  def drag_column(column, before:)
    source = find(".column[data-id='#{column.id}'] .column__header .block-row__handle")
    target = find(".column[data-id='#{before.id}']")

    native_drag(source.native, target.native)
  end
end
