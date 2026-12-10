# frozen_string_literal: true

require 'rails_helper'

# T13/S16 (odd/tasks/notes-sidebar-improvements.md): the row context-menu
# panel ("Renombrar"/"Eliminar") used to open as an absolutely positioned
# child inside `.sidebar-section` (overflow-y: auto), so near the bottom of
# the scrolled list it was clipped by the scroll container — invisible and
# unclickable. The `popover` controller now positions the panel with
# position: fixed computed from the trigger's rect (escaping every
# overflow/scroll container, also the board view's), flips ABOVE the trigger
# when it does not fit below the viewport, clamps inside the viewport, and
# closes on scroll/resize/outside click/Escape. Real browser driver required:
# getBoundingClientRect geometry and elementFromPoint hit-testing only exist
# in a rendered page.
RSpec.describe 'Popover panel positioning', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }

  # 30 notes in one folder: the NOTAS list overflows its 50/50 slot at the
  # fixed 1200x700 viewport, so the bottom rows really sit behind the
  # section's clipping edge. 15 boards overflow TABLEROS the same way (its
  # slot reaches the bottom edge of the viewport, where the flip has to
  # kick in).
  before do
    30.times { |n| create(:note, folder: folder, title: "Nota #{n}") }
    15.times { |n| create(:board, user: user, name: "Tablero #{n}") }

    driven_by(:selenium_chrome_headless)
    login_as(user, password)
    page.driver.browser.manage.window.resize_to(1200, 700)
  end

  # The sidebar remembers expanded folders across reloads (T9), so only expand
  # the folder when it is still collapsed. Done in one atomic browser step: a
  # Turbo swap between a `find` and an attribute read leaves a stale element.
  def expand_trabajo_folder
    page.execute_script(
      "const folder = [...document.querySelectorAll('.sidebar-section.notas li.folder')]" \
      ".find((el) => { const n = el.querySelector(':scope > .folder__row .folder__name');" \
      "return n && n.textContent.trim() === 'Trabajo'; });" \
      "if (folder && folder.classList.contains('collapsed')) " \
      "folder.querySelector(':scope > .folder__row .folder__header').click()"
    )
  end

  def scroll_section_to_bottom(name)
    page.execute_script(
      "const s = document.querySelector('.sidebar-section.#{name}'); s.scrollTop = s.scrollHeight"
    )
  end

  def scroll_section_down_by(name, delta)
    page.execute_script(
      "const s = document.querySelector('.sidebar-section.#{name}'); s.scrollTop += #{delta}"
    )
  end

  # Geometry of the ONE open popover panel and its trigger. `null` when no
  # panel is open (used to assert closing behaviour too).
  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  def open_panel_geometry
    page.evaluate_script(<<~JS)
      (() => {
        const panel = [...document.querySelectorAll('.context-menu__panel, .add-block__menu')]
          .find((el) => !el.hidden);
        if (!panel) return null;
        const trigger = panel.closest('.context-menu, .add-block, .sidebar-section__sort')
          .querySelector(':scope > button');
        const p = panel.getBoundingClientRect();
        const t = trigger.getBoundingClientRect();
        return {
          top: p.top, bottom: p.bottom, left: p.left, right: p.right,
          triggerTop: t.top, triggerBottom: t.bottom, triggerLeft: t.left, triggerRight: t.right,
          width: p.width, height: p.height, vw: window.innerWidth, vh: window.innerHeight
        };
      })()
    JS
  end
  # rubocop:enable Metrics/MethodLength

  # For each rendered option label: is the topmost element at the option's
  # center (inside the viewport, over any clip/stacking context) really the
  # option? A clipped or covered menu fails this even when it "exists".
  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  def option_clickable?(labels)
    page.evaluate_script(<<~JS)
      (() => {
        const panel = [...document.querySelectorAll('.context-menu__panel, .add-block__menu')]
          .find((el) => !el.hidden);
        if (!panel) return null;
        const hit = {};
        #{labels.to_json}.forEach((label) => {
          const option = [...panel.querySelectorAll('button, a')]
            .find((el) => el.textContent.trim() === label);
          if (!option) { hit[label] = false; return; }
          const r = option.getBoundingClientRect();
          const el = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
          hit[label] = !!(el && option.contains(el));
        });
        return hit;
      })()
    JS
  end
  # rubocop:enable Metrics/MethodLength

  def open_note_row_menu(title)
    row = find('.note', text: title)
    row.hover
    row.find('.context-menu__trigger').click
    expect(page).to have_selector('.note .context-menu__panel', visible: true)
    row
  end

  it 'opens the menu of the last visible note row entirely inside the viewport, options clickable' do
    visit root_path
    expand_trabajo_folder
    scroll_section_to_bottom('notas')

    row = open_note_row_menu('Nota 29')
    geometry = open_panel_geometry

    # Fully inside the viewport (fixed positioning escapes the section's
    # overflow-y: auto clip): no edge cut by the scroll container.
    expect(geometry['top']).to be >= 0
    expect(geometry['left']).to be >= 0
    expect(geometry['bottom']).to be <= geometry['vh']
    expect(geometry['right']).to be <= geometry['vw']

    # Both options are the real hit-test targets — nothing covers or clips
    # them (the old clipped panel returned the TABLEROS section instead).
    hits = option_clickable?(%w[Renombrar Eliminar])
    expect(hits['Renombrar']).to be(true)
    expect(hits['Eliminar']).to be(true)

    # The rename flow keeps working through the repositioned panel.
    row.find('.context-menu__option', text: 'Renombrar').click
    field = row.find('.inline-form__input')
    field.set('Plan Q3')
    field.send_keys(:enter)
    expect(page).to have_selector('.note__link', text: 'Plan Q3')
  end

  it 'opens the panel below the trigger for a row near the top' do
    visit root_path
    expand_trabajo_folder

    open_note_row_menu('Nota 0')
    geometry = open_panel_geometry

    expect(geometry['top']).to be >= geometry['triggerBottom'] - 1
  end

  it 'flips the panel above the trigger when it does not fit below (row at the viewport bottom edge)' do
    visit root_path
    expand_trabajo_folder
    # TABLEROS' 50/50 slot ends at the bottom edge of the viewport, so the
    # last scrolled board row is close enough to the bottom that the menu
    # cannot fit below it — the panel must open ABOVE the trigger.
    scroll_section_to_bottom('tableros')

    row = find('.board', text: 'Tablero 14')
    row.hover
    row.find('.context-menu__trigger').click
    expect(page).to have_selector('.board .context-menu__panel', visible: true)

    geometry = open_panel_geometry
    expect(geometry['bottom']).to be <= geometry['triggerTop'] + 1
  end

  it 'follows the trigger on scroll and closes only when the row scrolls out of view' do
    visit root_path
    expand_trabajo_folder
    scroll_section_to_bottom('notas')

    # A row in the MIDDLE of the visible rows: the small scroll below keeps
    # it inside the section's visible area, so the panel must stay open.
    open_note_row_menu('Nota 27')
    before = open_panel_geometry
    expected_offset = before['top'] - before['triggerBottom']

    # A real list scroll keeps the panel OPEN and GLUED to its trigger (same
    # offset from the trigger rect, within 1px) with clickable options — the
    # FOLLOW decision replaces the old close-on-scroll. The section is
    # already at scrollTop = scrollHeight, so scroll UP by a real delta
    # (down would be a no-op and fire no scroll event). The reposition is
    # rAF-throttled, so poll briefly until it has landed.
    scroll_section_down_by('notas', -40)
    after = nil
    20.times do
      after = open_panel_geometry
      break if after && ((after['top'] - after['triggerBottom']) - expected_offset).abs <= 1

      sleep 0.05
    end
    expect(after).not_to be_nil
    expect(after['top'] - after['triggerBottom']).to be_within(1).of(expected_offset)
    expect(option_clickable?(%w[Renombrar Eliminar])).to eq('Renombrar' => true, 'Eliminar' => true)

    # Scrolling the row completely out of the section's visible area closes
    # the panel (it must not float over unrelated content). 'Nota 0' sits at
    # the top of the long list; scrolling to the bottom takes it out of view.
    row = find('.note', text: 'Nota 0')
    row.hover
    row.find('.context-menu__trigger').click
    expect(page).to have_selector('.note .context-menu__panel', visible: true)

    scroll_section_to_bottom('notas')
    wait_for_closed_panel
  end

  # Scroll events are delivered asynchronously; poll briefly so asserting
  # "the panel closed" waits for the controller's scroll handler to run.
  def wait_for_closed_panel
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2
    loop do
      break if open_panel_geometry.nil?
      break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.05
    end
    expect(open_panel_geometry).to be_nil
  end

  it 'clicks a menu option of a bottom-edge row without any manual scroll after opening' do
    visit root_path
    expand_trabajo_folder
    scroll_section_to_bottom('notas')

    # Regression (T13 flakiness): Chromium's click machinery scrolls the
    # section a few px even for options inside the fixed panel — the panel
    # must survive that and complete the action.
    row = open_note_row_menu('Nota 29')
    row.find('.context-menu__option', text: 'Renombrar').click
    field = row.find('.inline-form__input')
    field.set('Plan Q3')
    field.send_keys(:enter)
    expect(page).to have_selector('.note__link', text: 'Plan Q3')
  end

  it 'closes the panel on Escape and outside click' do
    visit root_path
    expand_trabajo_folder
    scroll_section_to_bottom('notas')

    open_note_row_menu('Nota 29')
    page.execute_script(
      "document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))"
    )
    expect(open_panel_geometry).to be_nil

    open_note_row_menu('Nota 29')
    find('.sidebar-header').click
    expect(open_panel_geometry).to be_nil
  end

  it 'keeps the NOTAS sort menu fully visible with a clickable option while the list is scrolled' do
    visit root_path
    expand_trabajo_folder
    scroll_section_to_bottom('notas')

    find('.sidebar-section.notas .sidebar-section__sort .context-menu__trigger').click
    expect(page).to have_selector('.sidebar-section.notas .context-menu__panel', visible: true)

    geometry = open_panel_geometry
    expect(geometry['top']).to be >= 0
    expect(geometry['bottom']).to be <= geometry['vh']
    expect(geometry['right']).to be <= geometry['vw']
    expect(option_clickable?(['Nombre (A-Z)'])['Nombre (A-Z)']).to be(true)
  end

  it 'opens a board column context menu fully visible in the board view' do
    board = create(:board, user: user, name: 'Proyecto')
    create(:column, board: board, name: 'Por hacer')

    visit board_path(board)
    header = find('.column__header', text: 'Por hacer')
    header.hover
    header.find('.context-menu__trigger').click
    expect(page).to have_selector('.column__header .context-menu__panel', visible: true)

    geometry = open_panel_geometry
    expect(geometry['top']).to be >= 0
    expect(geometry['bottom']).to be <= geometry['vh']
    expect(geometry['right']).to be <= geometry['vw']
  end

  it 'opens the "Agregar bloque" picker fully visible in the note editor' do
    note = create(:note, folder: folder, title: 'Editor')

    visit note_path(note)
    find('.add-block__trigger').click
    expect(page).to have_selector('.add-block__menu', visible: true)

    geometry = open_panel_geometry
    expect(geometry['top']).to be >= 0
    expect(geometry['bottom']).to be <= geometry['vh']
    expect(option_clickable?(['Párrafo'])['Párrafo']).to be(true)
  end
end
