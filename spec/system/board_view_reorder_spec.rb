# frozen_string_literal: true

require 'rails_helper'

# WU3 column-reorder-ui (spec: column-reorder, reorder-persistence). Reorder
# LOGIC (renumbering, membership guard, cross-user rejection) is covered
# exhaustively at the request-spec level with synthetic `ids[]` params
# (spec/requests/columns_spec.rb) — per design.md's testing strategy, these
# system specs exist ONLY to prove `sortable_controller.js` (built WU2,
# reused here UNMODIFIED)/SortableJS wiring itself: a real drag fires the
# PATCH and the new order survives a reload (success case), and a stubbed
# server-side failure reverts the drag and shows the error banner (failure
# case) — not re-testing the logic. Drag helpers use `NativeDragHelper`
# (spec/support/native_drag_helper.rb), shared with
# `spec/system/note_editor_reorder_spec.rb` and
# `spec/system/board_view_task_reorder_spec.rb` — see that file's header
# comment for why synthetic native-drag events (not Capybara's Actions API)
# are needed to drive `sortable_controller.js`'s `forceFallback: false`
# native HTML5 drag mode reliably in headless Chrome.
RSpec.describe 'Board View column reorder (drag-and-drop)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done at 0/1/2
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:done) { board.columns.find_by(name: 'Done') }

  before do
    driven_by(:selenium_chrome_headless)
    # Same rationale as board_view_task_drag_spec.rb: `getBoundingClientRect()`
    # coordinates are viewport-relative — every column must be on-screen, and
    # the board area must be WIDE enough (past the 700px container query) that
    # the columns lay out HORIZONTALLY, the layout the drag specs exercise.
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  it 'dragging a column via its handle fires the reorder PATCH and the new order persists on reload' do
    visit board_path(board)

    drag_column(done, before: todo)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i }).to eq([done.id, todo.id, in_progress.id])

    visit board_path(board)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i }).to eq([done.id, todo.id, in_progress.id])
  end

  it 'reverts the dragged column to its pre-drag position and shows the error banner on a stubbed failure' do
    allow_any_instance_of(Column).to receive(:reposition_scope!)
      .and_raise(ActiveRecord::RecordNotFound, 'stub: reorder rejected')

    visit board_path(board)

    drag_column(done, before: todo)

    expect(page).to have_selector('.sortable-error', text: 'No se pudo reordenar', visible: true)
    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i }).to eq([todo.id, in_progress.id, done.id])
  end

  # Regression, mirrors the block-create fix `note_editor_reorder_spec.rb`
  # proves: `ColumnsController#create` already rendered the SAME wrapped
  # `columns/column` partial the initial board render uses (unlike
  # `BlocksController#create`'s original bug), so this proves a column
  # created via the inline affordance is immediately (same session, no
  # reload) both draggable itself AND does not break reordering the columns
  # around it.
  it 'a column created via the affordance is immediately draggable and does not break reordering the rest' do
    visit board_path(board)

    find('.column__add-trigger').click
    field = find('.column__add-form .composer__field')
    field.set('Review')
    field.send_keys(:enter)

    expect(page).to have_selector('.column__name', text: 'Review')
    new_column = board.columns.order(:position).last
    expect(page).to have_selector(".column[data-id='#{new_column.id}'] .block-row__handle")

    drag_column(done, before: todo)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([done.id, todo.id, in_progress.id, new_column.id])

    visit board_path(board)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([done.id, todo.id, in_progress.id, new_column.id])
  end

  # ------------------------------------------------------------------
  # boards-redesign B8 (S8/L9 "no se puede mover de lugar una columna
  # nueva", L10 follow-up "no me deja moverlas libremente"): the specs
  # above dispatch their drag events straight onto the TARGET COLUMN
  # element. A real browser drag never does that — the `dragover` events
  # land on whatever element is actually under the cursor: another
  # column's TASK CARDS (each a nested Sortable list of another group),
  # an empty column's drop area, the "+ Agregar tarjeta" affordance. The
  # specs below sweep the pointer along a real cursor path so the drag
  # events land on those nested elements, exactly as they do for a real
  # user.
  # ------------------------------------------------------------------

  # Column contents chosen so a drop "over the body of another column"
  # lands on every kind of nested content: To Do holds two task cards,
  # In Progress one, Done is empty (its dashed drop area).
  let!(:task_a) { create(:task, column: todo, name: 'A') }
  let!(:task_b) { create(:task, column: todo, name: 'B') }
  let!(:task_z) { create(:task, column: in_progress, name: 'Z') }

  it 'dragging a column over another column\'s task cards (real cursor path) reorders and persists' do
    visit board_path(board)

    # Source: Done's handle (its column header); drop over a TASK CARD body
    # in To Do, at the point a user would actually release the mouse.
    source = find(".column[data-id='#{done.id}'] .block-row__handle")
    drop_point = card_body_point(task_a)

    native_drag_along_path(source.native, drop_point)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([done.id, todo.id, in_progress.id])

    visit board_path(board)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([done.id, todo.id, in_progress.id])
  end

  it 'dragging a column over an empty column\'s drop area (real cursor path) reorders and persists' do
    visit board_path(board)

    # Source: To Do's handle (its column holds task cards, so the sweep
    # passes over them); drop onto the empty Done column's dashed drop area.
    source = find(".column[data-id='#{todo.id}'] .block-row__handle")
    drop_point = element_point(find("#column-#{done.id}-tasks").native)

    native_drag_along_path(source.native, drop_point)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([in_progress.id, done.id, todo.id])

    visit board_path(board)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([in_progress.id, done.id, todo.id])
  end

  it 'a column created via the affordance can be dragged to another place (real cursor path)' do
    visit board_path(board)

    find('.column__add-trigger').click
    field = find('.column__add-form .composer__field')
    field.set('Review')
    field.send_keys(:enter)

    expect(page).to have_selector('.column__name', text: 'Review')
    new_column = board.columns.order(:position).last

    source = find(".column[data-id='#{new_column.id}'] .block-row__handle")
    drop_point = card_body_point(task_a)

    native_drag_along_path(source.native, drop_point)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([new_column.id, todo.id, in_progress.id, done.id])

    visit board_path(board)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([new_column.id, todo.id, in_progress.id, done.id])
  end

  it 'reorders columns while the board is horizontally scrolled (5+ columns at 1280px)' do
    # 6 columns overflow the 1280px window's board area (min 188px + 10px gap
    # each) and scroll the row horizontally (.board-view overflow-x).
    %w[C1 C2 C3].each { |name| board.columns.create!(name: name) }
    page.driver.browser.manage.window.resize_to(1280, 900)
    visit board_path(board)

    overflow = page.evaluate_script(
      "(() => { const el = document.querySelector('.board-view'); return el.scrollWidth > el.clientWidth })()"
    )
    expect(overflow).to be(true)

    # Scroll to the right end of the columns (stopping short of the B10
    # add-column slot) so the last column's handle AND the drop target are
    # on-screen (the cursor never reaches the auto-scroll edge zone mid-drag),
    # then drag the LAST column leftward onto the Done column's body — the
    # sweep crosses the columns between them, exactly like a real drag.
    page.execute_script(<<~JS)
      const view = document.querySelector('.board-view')
      view.scrollLeft = 1e6
      view.scrollLeft -= document.querySelector('#add-column-affordance').offsetWidth + 24
    JS
    c1, c2, c3 = board.columns.order(:position).to_a.last(3)

    source = find(".column[data-id='#{c3.id}'] .block-row__handle")
    drop_point = element_point(find(".column[data-id='#{done.id}']").native, width_fraction: 0.5, height_fraction: 0.5)

    on_screen = page.evaluate_script(<<~JS)
      [document.querySelector(".column[data-id='#{c3.id}'] .block-row__handle"),
       document.querySelector(".column[data-id='#{done.id}']")].every((el) => {
        const r = el.getBoundingClientRect();
        return r.left >= 0 && r.right <= window.innerWidth && r.width > 0;
      })
    JS
    expect(on_screen).to be(true)

    native_drag_along_path(source.native, drop_point)

    # A long sweep over a shifted row cascades its swaps (every insertion
    # moves the row under the stationary cursor — real-user behavior too),
    # so the dragged column lands several slots left of the drop point. What
    # B8 must guarantee on a scrolled board: the drag reordered the board,
    # every other column kept its relative order, and it persisted.
    after_drag = page.all('.column[data-id]').map { |el| el['data-id'].to_i }
    expect(after_drag).not_to eq([todo.id, in_progress.id, done.id, c1.id, c2.id, c3.id])
    expect(after_drag.index(c3.id)).to be < after_drag.index(done.id)
    expect(after_drag - [c3.id]).to eq([todo.id, in_progress.id, done.id, c1.id, c2.id])

    visit board_path(board)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i }).to eq(after_drag)
  end

  def drag_column(column, before:)
    source = find(".column[data-id='#{column.id}'] .block-row__handle")
    target = find(".column[data-id='#{before.id}']")

    native_drag(source.native, target.native)
  end

  # A point over a task card's BODY — the card's overlay link, the element
  # a real cursor actually lands on (not the column element the on-target
  # helpers dispatch onto).
  def card_body_point(task)
    element_point(find(".task-card[data-id='#{task.id}'] .task-card__row").native)
  end
end
