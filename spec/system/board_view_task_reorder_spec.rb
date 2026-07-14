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
# Within-column drags reuse `spec/system/board_view_reorder_spec.rb`'s
# `drag_action` helper verbatim (Capybara's W3C Actions API, same
# `forceFallback` SortableJS config). Cross-column drags need a DENSER
# move stream (`drag_task_across_columns`/`hybrid_cdp_drag`, below) —
# verified via a byte-minimal, app-independent 2-list SortableJS
# reproduction: the W3C Actions API's `move_to(...duration:)` does not
# emit a dense enough synthetic mousemove stream for SortableJS's
# fallback-mode cross-list hit-testing (`_emulateDragOver`, polled every
# 50ms) to latch onto a DIFFERENT Sortable instance through to drop — the
# exact same gesture shape that reliably reorders WITHIN one list never
# crosses into a second one via that API alone, regardless of step count
# or pacing, in this headless Chrome/Selenium combination. A HYBRID
# approach fixes it: press and release still go through the Actions API
# (raw CDP `Input.dispatchMouseEvent` press/release was tried and,
# although it registers `pointerdown`/`mousedown` correctly, its
# `mouseReleased` never produces a `pointerup`/`mouseup` DOM event in this
# app — likely an implicit-pointer-capture interaction specific to this
# page's fuller DOM/controller set, not reproducible in the minimal
# fixture), but the MOVEMENT in between is replaced with a dense
# `Input.dispatchMouseEvent` "mouseMoved" stream (a real mouse naturally
# reports position continuously; `move_to(...duration:)` does not). This
# closes an automation-fidelity gap, not a production behavior
# difference: a real user's browser drag already fires the correct
# request either way, per `spec/requests/tasks_spec.rb`'s exhaustive
# synthetic-param coverage of the underlying `#move` endpoint.
RSpec.describe 'Board View task reorder and cross-column move (drag-and-drop)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done at 0/1/2
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:task_a) { create(:task, column: todo, name: 'A') }
  let!(:task_b) { create(:task, column: todo, name: 'B') }
  let!(:task_z) { create(:task, column: in_progress, name: 'Z') }

  before do
    driven_by(:selenium_chrome_headless)
    # CDP `Input.dispatchMouseEvent` (cdp_drag, below) uses viewport-relative
    # coordinates with no auto-scroll, unlike the higher-level Actions API —
    # the window must be wide enough that every column in these specs is
    # already on-screen without needing a `.board-view` horizontal scroll.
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
    expect(page).to have_selector(".task-card[data-id='#{new_task.id}'] .block-row__handle")

    drag_task(task_b, before: task_a)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id, new_task.id])

    visit board_path(board)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id, new_task.id])
  end

  def task_ids_in(column)
    page.all("#column-#{column.id}-tasks .task-card[data-id]").map { |el| el['data-id'].to_i }
  end

  def drag_task(task, before:)
    source = find(".task-card[data-id='#{task.id}'] .block-row__handle")
    target = find(".task-card[data-id='#{before.id}']")

    drag_action(source.native, target.native).perform
  end

  def drag_action(source, target)
    page.driver.browser.action
        .move_to(source)
        .pointer_down
        .pause(duration: 0.1)
        .move_by(0, -10, duration: 0.1)
        .pause(duration: 0.1)
        .move_to(target, duration: 0.3)
        .pause(duration: 0.2)
        .pointer_up
  end

  def drag_task_across_columns(task, before:)
    source = find(".task-card[data-id='#{task.id}'] .block-row__handle")
    target = find(".task-card[data-id='#{before.id}']")

    hybrid_cdp_drag(source.native, target.native)
  end

  # See the file header comment for why cross-column drags need this
  # instead of `drag_action`/the Actions API alone. Press (`pointer_down`)
  # and release (`pointer_up`) go through the Actions API, exactly like
  # `drag_action`, so the drop reliably fires SortableJS's `end` event; the
  # traversal in between is a dense, real-time-paced raw CDP
  # `Input.dispatchMouseEvent` "mouseMoved" stream, which is what
  # SortableJS's fallback-mode cross-list hit-testing (`_emulateDragOver`,
  # polled every 50ms) needs to see to latch onto the destination list.
  # rubocop:disable Metrics/AbcSize, Metrics/MethodLength -- test-only drag
  # simulation helper (see comment above); splitting it further would
  # obscure the single linear press -> dense-move -> release sequence.
  def hybrid_cdp_drag(source, target)
    browser = page.driver.browser
    browser.action.move_to(source).pointer_down.perform
    sleep 0.1
    browser.action.move_to(source).move_by(0, -10).perform
    sleep 0.1

    from = cdp_point(source.rect, y_offset: -10)
    to = cdp_point(target.rect)

    steps = 40
    steps.times do |i|
      progress = (i + 1).to_f / steps
      dispatch_cdp_mouse_event('mouseMoved', from[:x] + ((to[:x] - from[:x]) * progress),
                               from[:y] + ((to[:y] - from[:y]) * progress), buttons: 1)
      sleep 0.02
    end
    sleep 0.3

    browser.action.move_to(target).pointer_up.perform
    sleep 0.5
  end
  # rubocop:enable Metrics/AbcSize, Metrics/MethodLength

  def cdp_point(rect, y_offset: 0)
    { x: rect.x + (rect.width / 2.0), y: rect.y + y_offset + (rect.height / 2.0) }
  end

  def dispatch_cdp_mouse_event(event_type, event_x, event_y, buttons:)
    bridge = page.driver.browser.instance_variable_get(:@bridge)
    bridge.send(:execute, :send_command, {}, {
                  cmd: 'Input.dispatchMouseEvent',
                  params: { type: event_type, x: event_x, y: event_y,
                            button: buttons.zero? ? 'none' : 'left', buttons: buttons, clickCount: 1 }
                })
  end
end
