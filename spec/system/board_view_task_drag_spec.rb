# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B2 (spec S1 "el drag and drop no se siente natural", S5
# cards are dragged from "Toda la tarjeta"; mockup
# design/boards-redesign/02-tarjetas-ricas.html). These specs pin the DRAG
# EXPERIENCE that B2 adds on top of the WU4 wiring already covered by
# spec/system/board_view_task_reorder_spec.rb (reorder/move PATCHes, revert
# on failure, nested-instance regression — not duplicated here):
#
# - a card is dragged from anywhere on it (no grip handle on cards), while a
#   plain click anywhere still opens the Task Detail and a drag never does;
# - a dashed drop placeholder is visible in the list while dragging and a
#   lifted drag preview is handed to the browser (mockup ".placeholder" /
#   ".floating");
# - an empty column shows the mockup's "Arrastra una tarjeta aquí" drop area
#   and accepts a drop into it;
# - column counts and the Done-column muted style are correct right after a
#   cross-column move, without a reload;
# - touch stays scrollable (delay on touch only), the ~150ms reflow
#   animation and edge auto-scroll stay on, and none of the motion survives
#   prefers-reduced-motion (mockup media query).
#
# Drags reuse `NativeDragHelper` (spec/support/native_drag_helper.rb) — its
# phase-based `begin_native_drag`/`complete_native_drag` variants exist for
# the specs that must observe the UI BETWEEN dragstart and drop.
RSpec.describe 'Board View task drag experience (B2 whole-card drag and drop feel)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done at 0/1/2
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task_a) { create(:task, column: todo, name: 'A', description: 'Primera') }
  let!(:task_b) { create(:task, column: todo, name: 'B', description: 'Segunda') }
  let!(:task_z) { create(:task, column: in_progress, name: 'Z') }
  let(:empty_list_selector) { "#column-#{done.id}-tasks" }

  before do
    driven_by(:selenium_chrome_headless)
    # Same rationale as board_view_task_reorder_spec.rb: `getBoundingClientRect()`
    # coordinates are viewport-relative — every column must be on-screen.
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  it 'drags a task from anywhere on the card into another column and a drag never opens the task detail' do
    visit board_path(board)

    # Source is the card BODY (its description text), not a grip handle and
    # not the name link — S5 "Toda la tarjeta".
    native_drag(card(task_b).find('.task-card__description').native, card(task_z).native)

    expect(task_ids_in(in_progress)).to eq([task_z.id, task_b.id])
    expect(task_ids_in(todo)).to eq([task_a.id])
    # A drag is not a click: the Task Detail modal must not have opened and
    # the page must not have navigated.
    expect(page).to have_no_selector('dialog[open]')
    expect(page).to have_current_path(board_path(board))

    visit board_path(board)

    expect(task_ids_in(in_progress)).to eq([task_z.id, task_b.id])
    expect(task_ids_in(todo)).to eq([task_a.id])
  end

  it 'opens the task detail with a plain click anywhere on the card' do
    visit board_path(board)

    # Clicking the card's own box (not its name link): the transparent
    # overlay anchor is what receives the click — that IS the feature.
    card(task_a).click

    expect(page).to have_selector('dialog.task-detail-dialog[open]')
    expect(page).to have_field('task[name]', with: 'A')
  end

  # boards-redesign S11 (L13 follow-up: "El arrastrar trajeta aqui, estaria
  # bien que solo aparesca cuando intento hacer drag and drop de una
  # tarjeta"): the dashed "Arrastra una tarjeta aquí" area must exist ONLY
  # while a CARD drag is underway — hidden at rest, hidden while a COLUMN is
  # dragged, gone again after the drop — while the empty column keeps
  # accepting a drop during a card drag (B2 behavior).
  it 'shows the dashed drop area on an empty column only while a card is being dragged, and accepts a drop into it' do
    visit board_path(board)

    # At rest (no drag anywhere): no drop area at all.
    expect(empty_area_style['content']).to eq('none')
    expect(empty_area_style['borderTopStyle']).to eq('none')

    # While a CARD drag is underway the area appears.
    begin_native_drag(card(task_b).native)
    expect(empty_area_style['content']).to eq('"Arrastra una tarjeta aquí"')
    expect(empty_area_style['borderTopStyle']).to eq('dashed')

    # ...and the empty column still accepts the drop into the area.
    complete_native_drag(find(empty_list_selector).native)
    expect(task_ids_in(done)).to eq([task_b.id])
    expect(task_ids_in(todo)).to eq([task_a.id])

    # After the drop the area is gone again.
    expect(empty_area_style['content']).to eq('none')
    expect(empty_area_style['borderTopStyle']).to eq('none')

    visit board_path(board)

    expect(task_ids_in(done)).to eq([task_b.id])
    expect(task_ids_in(todo)).to eq([task_a.id])
  end

  it 'keeps the empty-column drop area hidden while a column is being dragged' do
    visit board_path(board)

    begin_native_drag(find(".column[data-id='#{todo.id}'] .block-row__handle").native)
    expect(empty_area_style['content']).to eq('none')
    expect(empty_area_style['borderTopStyle']).to eq('none')

    # Dropping the dragged column onto the empty column still reorders the
    # board (column drag) — and the area stays hidden after the drop.
    complete_native_drag(find(".column[data-id='#{done.id}']").native)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([in_progress.id, done.id, todo.id])
    expect(empty_area_style['content']).to eq('none')
  end

  it 'shows a dashed drop placeholder in the list while dragging and cleans it up on drop' do
    visit board_path(board)

    begin_native_drag(card(task_b).native)

    expect(page).to have_selector('.task-card.sortable-ghost')
    ghost_border = page.evaluate_script(
      "getComputedStyle(document.querySelector('.task-card.sortable-ghost')).borderTopStyle"
    )
    expect(ghost_border).to eq('dashed')

    complete_native_drag(card(task_a).native)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])
    expect(page).to have_no_selector('.task-card.sortable-ghost')
  end

  it 'shows a lifted drag preview while dragging and removes it on drop' do
    visit board_path(board)

    begin_native_drag(card(task_b).native)

    expect(page).to have_selector('.sortable-drag-preview[aria-hidden="true"]')
    dims = page.evaluate_script(<<~JS)
      (() => {
        const preview = document.querySelector('.sortable-drag-preview');
        const card = document.querySelector(".task-card[data-id='#{task_b.id}']");
        return { previewWidth: preview.offsetWidth, cardWidth: card.offsetWidth,
                 transform: getComputedStyle(preview).transform };
      })()
    JS
    expect(dims['previewWidth']).to eq(dims['cardWidth'])
    # The mockup's lifted card is tilted; reduced motion is covered below.
    expect(dims['transform']).not_to eq('none')

    complete_native_drag(card(task_a).native)

    expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])
    expect(page).to have_no_selector('.sortable-drag-preview')
  end

  it 'updates column counts and the Done muted style right after a cross-column move, without a reload' do
    task_d = create(:task, column: done, name: 'D')
    visit board_path(board)

    expect(column_badge_count('To Do')).to eq('2')
    expect(column_badge_count('Done')).to eq('1')

    native_drag(card(task_b).native, card(task_d).native)

    expect(task_ids_in(done)).to eq([task_d.id, task_b.id])
    expect(column_badge_count('To Do')).to eq('1')
    expect(column_badge_count('Done')).to eq('2')
    expect(card(task_b)['data-muted']).to eq('true')

    native_drag(card(task_b).native, card(task_z).native)

    expect(task_ids_in(in_progress)).to eq([task_z.id, task_b.id])
    expect(column_badge_count('Done')).to eq('1')
    expect(column_badge_count('In Progress')).to eq('2')
    expect(card(task_b)['data-muted']).to eq('false')
  end

  it 'keeps the drag feel configuration: 150ms reflow, touch delay, auto-scroll, and no card handle' do
    visit board_path(board)

    tasks = sortable_options_for("#column-#{todo.id}-tasks")
    expect(tasks['animation']).to eq(150)
    expect(tasks['easing']).to eq('cubic-bezier(.2,.8,.2,1)')
    # On touch the drag starts only after a delay, so a scroll gesture still
    # scrolls the board instead of starting a drag.
    expect(tasks['delayOnTouchOnly']).to be(true)
    expect(tasks['delay']).to be_positive
    expect(tasks['scroll']).to be(true)
    # Whole-card drag: the task mount has NO handle restriction.
    expect(tasks['handle']).to be_nil

    columns = sortable_options_for("#board-#{board.id}-columns-list")
    expect(columns['handle']).to eq('.block-row__handle')
  end

  it 'disables the drag motion under prefers-reduced-motion' do
    emulate_reduced_motion
    visit board_path(board)

    expect(sortable_options_for("#column-#{todo.id}-tasks")['animation']).to eq(0)

    # CSS side: the tilted preview loses its motion too.
    tilt = page.evaluate_script(<<~JS)
      (() => {
        const el = document.createElement('div');
        el.className = 'sortable-drag-preview';
        document.body.appendChild(el);
        const transform = getComputedStyle(el).transform;
        el.remove();
        return transform;
      })()
    JS
    expect(tilt).to eq('none')
  ensure
    # Reset the emulation so it cannot leak into other examples sharing the
    # browser process.
    emulate_reduced_motion(enabled: false)
  end

  it 'keeps the context menu and inline rename working, and controls inside the card never start a drag' do
    visit board_path(board)

    row = card(task_a)
    row.hover
    row.find('.context-menu__trigger').click
    row.find('.context-menu__option', text: 'Renombrar').click

    field = row.find('.inline-form__input')
    field.set('A (renombrada)')
    field.send_keys(:enter)

    expect(page).to have_selector('.task-card__name', text: 'A (renombrada)')
    expect(task_a.reload.name).to eq('A (renombrada)')

    # A drag attempt starting ON the context-menu trigger must never move
    # the card (spec S5: the menu "does not start a drag and keeps working").
    row_b = card(task_b)
    row_b.hover
    native_drag(row_b.find('.context-menu__trigger').native, card(task_a).native, wait_for_persist: false)

    expect(task_ids_in(todo)).to eq([task_a.id, task_b.id])
  end

  def card(task)
    find(".task-card[data-id='#{task.id}']")
  end

  # Computed style of the empty column's ::after drop area — the dashed
  # "Arrastra una tarjeta aquí" box (board_view.css). `content: none` means
  # the area does not exist.
  def empty_area_style
    page.evaluate_script(<<~JS)
      (() => {
        const s = getComputedStyle(document.querySelector('#{empty_list_selector}'), '::after');
        return { content: s.content, borderTopStyle: s.borderTopStyle };
      })()
    JS
  end

  # Via Selenium's own `HasCDP` extension on the browser object (Selenium
  # 4.45 removed `execute_cdp_cmd`; going straight to the browser also
  # bypasses Capybara's ChromeDriver `execute_cdp` prepend, whose
  # kwargs-forwarding `super` cannot take a params hash). `false` resets.
  def emulate_reduced_motion(enabled: true)
    features = enabled ? [{ name: 'prefers-reduced-motion', value: 'reduce' }] : []
    page.driver.browser.execute_cdp('Emulation.setEmulatedMedia', features: features)
  end

  def task_ids_in(column)
    page.all("#column-#{column.id}-tasks .task-card[data-id]").map { |el| el['data-id'].to_i }
  end

  def column_badge_count(name)
    find('.column', text: name).find('.column__count').text
  end

  # Reads the mounted Sortable instance's effective options off the list
  # element. Sortable 1.15.7 stores the instance under an enumerable own
  # property named "Sortable<creation timestamp>" (the `expando`), which is
  # the only observable window into the mounted configuration.
  def sortable_options_for(list_selector)
    page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('#{list_selector}');
        const o = el[Object.keys(el).find((k) => k.startsWith('Sortable'))]?.options;
        if (!o) return null;
        return { animation: o.animation, easing: o.easing, delay: o.delay,
                 delayOnTouchOnly: o.delayOnTouchOnly, scroll: o.scroll, handle: o.handle || null };
      })()
    JS
  end
end
