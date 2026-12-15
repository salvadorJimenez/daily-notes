# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T5b (S4): the table controls bar — add/remove rows and
# columns and delete the table while the caret is inside a cell. Real
# browser driver (selenium_chrome_headless): the bar is a floating-ui
# positioned DOM element and every action is a ProseMirror command whose
# STORED result (autosaved Note#body), the collapsed caret and the
# one-step undo are what the examples assert. Waits are deadline loops
# that raise on timeout (never Timeout.timeout, no fixed sleeps — the
# lessons recorded in continuous-editor L12/L14).
#
# DECISION (pinned by the disabled-state example): on a 1-row table
# "Eliminar fila" is DISABLED, and on a 1-column table "Eliminar columna" —
# instead of silently deleting the whole table. prosemirror-tables' own
# deleteRow/deleteColumn refuse the last row/column anyway (the server
# requires at least one row/cell), so the disabled buttons match reality
# and "Eliminar tabla" is the explicit way out.
#
# DECISIONS (verification round 2): "Agregar fila arriba" is DISABLED while
# the caret is in the FIRST row (the header row) — the header is the
# table's first row by convention, so no body row is ever inserted above
# it. The bar is anchored to the caret's CELL (not the whole table) so
# scrolling a tall table never drags it off-screen, and it sits BELOW the
# active row (flipping above it near the viewport bottom), so it never
# covers the active row's text, the note title or the sidebar.
RSpec.describe 'Note editor table controls (continuous-editor T5b)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let(:editor) { find('.note-editor__document .ProseMirror') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  # The short-viewport example shrinks the browser window; the resize must
  # not leak into the specs that run after this file (observed: with an
  # 800x413 window the sidebar scrolls and its sticky section header
  # intercepted note_search's link clicks). 1280x800 is the desktop size
  # the slash-menu spec's setup uses.
  after { page.driver.browser.manage.window.resize_to(1280, 800) }

  it 'shows the bar with the 7 Spanish controls in a cell and hides it outside tables' do
    insert_table
    wait_for_bar('visible', 'the bar did not appear inside a table cell')

    expect(page).to have_selector(".note-editor__table-controls[role='toolbar']")
    expect(page).to have_selector('.note-editor__table-controls button', count: 7)
    # The hint names the PLATFORM key (set from JS; headless Chrome on a
    # Mac reports a Mac platform → "⌘⌥T", elsewhere "Ctrl+Alt+T").
    expect(page).to have_selector('.note-editor__table-controls-hint', text: expected_key_hint)
    [
      'Agregar fila arriba', 'Agregar fila abajo',
      'Agregar columna a la izquierda', 'Agregar columna a la derecha',
      'Eliminar fila', 'Eliminar columna', 'Eliminar tabla'
    ].each do |title|
      expect(page).to have_selector("button[title='#{title}']")
    end

    3.times { editor.send_keys(:arrow_down) } # out of the table, into the paragraph below
    wait_for_bar('hidden', 'the bar stayed visible outside the table')
  end

  it 'stays hidden on load when the document starts with a table and the editor has no focus' do
    note.update!(body: stored_table_document)
    visit note_path(note)
    expect(page).to have_selector('.ProseMirror table th', count: 2)
    wait_for_bar('hidden', 'the bar showed on load without any focus')

    find('.sidebar-search__input').click # focus elsewhere: it must stay hidden
    wait_for_bar('hidden', 'the bar showed after clicking the search box')

    find('.ProseMirror table th', match: :first).click # caret into a cell: it shows
    wait_for_bar('visible', 'the bar did not appear after clicking a cell')
  end

  describe 'the seven actions: stored body, collapsed caret, typing appends' do
    it 'agregar fila arriba adds a body row above and keeps the caret at the end of its own cell' do
      marker_table
      run_control('Agregar fila arriba')

      wait_for_stored_state { rows.count == 4 }
      expect(cell_types_of(0)).to eq(%w[tableHeader tableHeader tableHeader])
      # A new row always carries BODY cells, even above the header row.
      expect(cell_types_of(1)).to eq(%w[tableCell tableCell tableCell])
      expect(cell_text(1, 1)).to eq('')
      expect(caret_state).to include('empty' => true, 'inCell' => true)

      editor.send_keys('X')
      wait_for_stored_state { cell_text(2, 1) == 'BX' }
      expect(cell_text(2, 1)).to eq('BX')
    end

    it 'agregar fila abajo adds a body row below and keeps the caret in its own cell' do
      marker_table
      run_control('Agregar fila abajo')

      wait_for_stored_state { rows.count == 4 }
      expect(cell_types_of(1)).to eq(%w[tableCell tableCell tableCell])
      expect(cell_text(1, 1)).to eq('B')
      expect(cell_text(2, 1)).to eq('')
      expect(caret_state).to include('empty' => true, 'inCell' => true)

      editor.send_keys('X')
      wait_for_stored_state { cell_text(1, 1) == 'BX' }
      expect(cell_text(1, 1)).to eq('BX')
    end

    it 'agregar columna a la izquierda shifts the marker right and keeps the header row headers' do
      marker_table
      run_control('Agregar columna a la izquierda')

      wait_for_stored_state { cell_types_of(0).count == 4 }
      expect(cell_types_of(0)).to eq(%w[tableHeader tableHeader tableHeader tableHeader])
      expect(cell_types_of(1)).to eq(%w[tableCell tableCell tableCell tableCell])
      expect(cell_text(1, 2)).to eq('B')
      expect(caret_state).to include('empty' => true, 'inCell' => true)

      editor.send_keys('X')
      wait_for_stored_state { cell_text(1, 2) == 'BX' }
      expect(cell_text(1, 2)).to eq('BX')
    end

    it 'agregar columna a la derecha keeps the caret in its own cell and adds empty cells' do
      marker_table
      run_control('Agregar columna a la derecha')

      wait_for_stored_state { cell_types_of(0).count == 4 }
      expect(cell_types_of(0)).to eq(%w[tableHeader tableHeader tableHeader tableHeader])
      expect(cell_text(1, 1)).to eq('B')
      expect(cell_text(1, 2)).to eq('')
      expect(caret_state).to include('empty' => true, 'inCell' => true)

      editor.send_keys('X')
      wait_for_stored_state { cell_text(1, 1) == 'BX' }
      expect(cell_text(1, 1)).to eq('BX')
    end

    it 'eliminar fila removes the caret row and lands the caret collapsed in the cell below it' do
      marker_table
      run_control('Eliminar fila')

      wait_for_stored_state { rows.count == 2 }
      expect(cell_types_of(0)).to eq(%w[tableHeader tableHeader tableHeader])
      expect(cell_types_of(1)).to eq(%w[tableCell tableCell tableCell])
      expect(caret_state).to include('empty' => true, 'inCell' => true)

      editor.send_keys('X')
      wait_for_stored_state { cell_text(1, 1) == 'X' }
      expect(cell_text(1, 1)).to eq('X')
    end

    it 'eliminar columna removes the caret column and lands the caret collapsed in the remaining cell' do
      marker_table
      run_control('Eliminar columna')

      wait_for_stored_state { cell_types_of(0).count == 2 }
      expect(cell_types_of(0)).to eq(%w[tableHeader tableHeader])
      expect(cell_types_of(1)).to eq(%w[tableCell tableCell])
      expect(caret_state).to include('empty' => true, 'inCell' => true)

      editor.send_keys('X')
      wait_for_stored_state { cell_text(1, 1) == 'X' }
      expect(cell_text(1, 1)).to eq('X')
    end

    it 'eliminar tabla removes the whole table, keeps the text above and one undo restores it' do
      insert_table
      editor.send_keys(:arrow_up, 'Hola') # gap cursor above the table → a paragraph above
      wait_for_stored_state { stored_types == %w[paragraph table paragraph] }

      find('.ProseMirror table th', match: :first).click # caret back into a cell
      run_control('Eliminar tabla')
      wait_for_stored_state { stored_types == %w[paragraph paragraph] }
      expect(node_text_at(0)).to eq('Hola')
      expect(caret_state).to include('empty' => true, 'inCell' => false)

      cross_history_group_delay # the typed X is its own undo step, apart from the deletion
      editor.send_keys('X') # typing below appends, never replaces
      wait_for_stored_state { node_text_at(1) == 'X' }
      expect(node_text_at(1)).to eq('X')

      # ONE undo per keystroke with the platform Mod key: the first removes
      # the typed X, the second the deletion.
      editor.send_keys([mod_key, 'z'])
      editor.send_keys([mod_key, 'z'])
      wait_for_stored_state { stored_types == %w[paragraph table paragraph] }
      expect(node_text_at(0)).to eq('Hola')
    end

    it 'eliminar tabla puts the caret at the END of the paragraph below (typing appends)' do
      insert_table
      editor.send_keys(:arrow_up, 'Hola') # paragraph above via the gap cursor
      wait_for_stored_state { stored_types == %w[paragraph table paragraph] }
      4.times { editor.send_keys(:arrow_down) } # below the table (row by row)
      editor.send_keys('Abajo')
      wait_for_stored_state do
        stored_types == %w[paragraph table paragraph] && node_text_at(2) == 'Abajo'
      end

      find('.ProseMirror table th', match: :first).click
      run_control('Eliminar tabla')
      # 'Abajo' WAS the trailing paragraph, so deleting the table leaves
      # exactly [Hola, Abajo] (TrailingNode only guards after a table).
      wait_for_stored_state { stored_types == %w[paragraph paragraph] }
      editor.send_keys('Z')
      wait_for_stored_state { node_text_at(1) == 'AbajoZ' }
      expect(node_text_at(1)).to eq('AbajoZ')
    end
  end

  it 'undoes agregar fila arriba in ONE step (previous table restored exactly)' do
    marker_table
    snapshot = body.deep_dup
    cross_history_group_delay # the row insertion must be its own undo step, apart from typing 'B'
    run_control('Agregar fila arriba')
    wait_for_stored_state { rows.count == 4 }

    editor.send_keys([mod_key, 'z']) # exactly one undo
    wait_for_stored_state { rows.count == 3 }
    expect(body).to eq(snapshot)
  end

  it 'disables what cannot apply: Eliminar fila on a 1-row table, Eliminar columna on a 1-column table' do
    insert_shape(1, 3)
    wait_for_bar('visible', 'the bar did not appear in the 1-row table')
    expect(find("button[title='Eliminar fila']")).to be_disabled
    expect(find("button[title='Eliminar columna']")).not_to be_disabled
    expect(find("button[title='Agregar fila abajo']")).not_to be_disabled

    insert_shape(3, 1)
    wait_for_bar('visible', 'the bar did not appear in the 1-column table')
    expect(find("button[title='Eliminar columna']")).to be_disabled
    expect(find("button[title='Eliminar fila']")).not_to be_disabled
  end

  it 'disables Agregar fila arriba in the header row: the header stays the first row' do
    insert_table # the caret starts in the first HEADER cell
    wait_for_bar('visible', 'the bar did not appear in the header cell')
    expect(find("button[title='Agregar fila arriba']")).to be_disabled

    3.times { editor.send_keys(:tab) } # into the first BODY row
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    loop do
      raise 'timed out waiting for Agregar fila arriba to enable in a body row' if deadline_passed?(deadline)

      break unless find("button[title='Agregar fila arriba']").disabled?

      sleep 0.05
    end
    expect(find("button[title='Agregar fila arriba']")).not_to be_disabled
  end

  describe 'keyboard reachability (no mouse needed)' do
    it 'opens the bar with Mod-Alt-T, moves with Tab, activates with Enter and returns focus to the cell' do
      marker_table
      page.send_keys([:control, :alt, 't'], [:meta, :alt, 't'])
      wait_for_active_element("button[title='Agregar fila arriba']", 'Mod-Alt-T did not focus the first control')

      page.send_keys(:tab)
      wait_for_active_element("button[title='Agregar fila abajo']", 'Tab did not move inside the bar')

      page.send_keys(:enter)
      wait_for_stored_state { rows.count == 4 }
      expect(page.evaluate_script(
               "document.activeElement === document.querySelector('.ProseMirror')"
             )).to be(true)
      editor.send_keys('X')
      wait_for_stored_state { cell_text(1, 1) == 'BX' }
      expect(cell_text(1, 1)).to eq('BX')
    end

    it 'closes with Escape back into the cell and re-arms when the caret moves to another cell' do
      marker_table
      page.send_keys([:control, :alt, 't'], [:meta, :alt, 't'])
      wait_for_active_element("button[title='Agregar fila arriba']", 'Mod-Alt-T did not focus the bar')

      page.send_keys(:escape)
      wait_for_bar('hidden', 'Escape did not close the bar')
      wait_for_active_element('.ProseMirror', 'Escape did not return the focus to the editor')

      page.send_keys(:arrow_down) # caret into another cell → the bar re-arms
      wait_for_bar('visible', 'the bar did not re-arm when the caret moved to another cell')
    end

    it 'hides when the focus leaves the bar (Tab past the last control, an outside click)' do
      marker_table
      page.send_keys([:control, :alt, 't'], [:meta, :alt, 't'])
      wait_for_active_element("button[title='Agregar fila arriba']", 'Mod-Alt-T did not focus the bar')

      7.times { page.send_keys(:tab) } # past all 7 controls
      wait_for_bar('hidden', 'the bar stayed visible when the focus left the bar')

      find('.ProseMirror table td', match: :first).click # back into a BODY cell
      wait_for_bar('visible', 'the bar did not come back with the caret in the cell')
      page.send_keys([:control, :alt, 't'], [:meta, :alt, 't'])
      wait_for_active_element("button[title='Agregar fila arriba']", 'Mod-Alt-T did not focus the bar again')
      find('.sidebar-section__header', match: :first).click
      wait_for_bar('hidden', 'the bar stayed visible after an outside click with a control focused')
    end

    it 're-opens with Mod-Alt-T after Escape in the same cell and over a text selection' do
      marker_table
      page.send_keys([:control, :alt, 't'], [:meta, :alt, 't'])
      wait_for_active_element("button[title='Agregar fila arriba']", 'Mod-Alt-T did not focus the bar')
      page.send_keys(:escape)
      wait_for_bar('hidden', 'Escape did not close the bar')

      page.send_keys([:control, :alt, 't'], [:meta, :alt, 't'])
      wait_for_active_element(
        "button[title='Agregar fila arriba']", 'Mod-Alt-T did not re-open the bar after Escape'
      )

      page.send_keys(:escape)
      wait_for_bar('hidden', 'Escape did not close the bar a second time')
      editor.send_keys(%i[shift arrow_left]) # select the cell's text
      wait_for_bar('hidden', 'the bar did not hide under the text selection')
      page.send_keys([:control, :alt, 't'], [:meta, :alt, 't'])
      wait_for_active_element(
        "button[title='Agregar fila arriba']", 'Mod-Alt-T did not open the bar over a text selection'
      )
    end

    it 'does nothing with Mod-Alt-T outside a table (no conflict with the other shortcuts)' do
      visit note_path(note)
      editor.click
      editor.send_keys('Hola')
      page.send_keys([:control, :alt, 't'], [:meta, :alt, 't'])

      expect(page.evaluate_script(
               "document.activeElement === document.querySelector('.ProseMirror')"
             )).to be(true)
      wait_for_bar('hidden', 'the bar appeared outside a table')
    end
  end

  it 'anchors to the caret cell, inside the viewport, without covering title or sidebar' do
    insert_table
    # Bar hidden: the caret below the table. Then bar visible: the caret in
    # a cell. SAME document content — only the bar appears/disappears.
    3.times { editor.send_keys(:arrow_down) }
    wait_for_bar('hidden', 'the bar stayed visible below the table')
    before = document_geometry

    find('.ProseMirror table th', match: :first).click # caret back into a cell
    wait_for_bar('visible', 'the bar did not appear in the header cell')

    geometry = JSON.parse(page.evaluate_script(<<~JS))
      (() => {
        const bar = document.querySelector('.note-editor__table-controls');
        const barRect = bar.getBoundingClientRect();
        const title = document.querySelector('.note-editor__title').getBoundingClientRect();
        const main = document.querySelector('.main-panel').getBoundingClientRect();
        const cell = document.querySelector('.ProseMirror th').getBoundingClientRect();
        const intersects = (a, b) => a.left < b.right && a.right > b.left &&
                                     a.top < b.bottom && a.bottom > b.top;
        return JSON.stringify({
          position: getComputedStyle(bar).position,
          zIndex: Number(getComputedStyle(bar).zIndex),
          surface: getComputedStyle(bar).backgroundColor,
          left: barRect.left, right: barRect.right, top: barRect.top, bottom: barRect.bottom,
          innerWidth: window.innerWidth, innerHeight: window.innerHeight,
          mainLeft: main.left, titleOverlap: intersects(barRect, title),
          activeCellOverlap: intersects(barRect, cell)
        });
      })()
    JS

    expect(geometry['position']).to eq('fixed')
    expect(geometry['zIndex']).to be >= 30
    expect(geometry['surface']).not_to eq('rgba(0, 0, 0, 0)')
    # BOTH edges of the bar stay inside the viewport.
    expect(geometry['left']).to be >= 0
    expect(geometry['right']).to be <= geometry['innerWidth']
    expect(geometry['top']).to be >= 0
    expect(geometry['bottom']).to be <= geometry['innerHeight']
    # Neither the sidebar nor the note title, and not the active row's text.
    expect(geometry['left']).to be >= geometry['mainLeft']
    expect(geometry['titleOverlap']).to be(false)
    expect(geometry['activeCellOverlap']).to be(false)
    # The bar is out of the flow: the document does not move when it shows.
    after = document_geometry
    expect(after['docTop']).to be_within(0.5).of(before['docTop'])
    expect(after['docHeight']).to be_within(0.5).of(before['docHeight'])
  end

  it 'fits a 600px-wide window: every control stays fully inside the viewport' do
    insert_table
    wait_for_bar('visible', 'the bar did not appear')
    page.driver.browser.manage.window.resize_to(600, 800)

    fit = nil
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    loop do
      raise 'timed out waiting for the bar to fit the 600px window' if deadline_passed?(deadline)

      fit = JSON.parse(page.evaluate_script(<<~JS))
        (() => {
          const bar = document.querySelector('.note-editor__table-controls');
          const barRect = bar.getBoundingClientRect();
          let out = 0;
          bar.querySelectorAll('button').forEach((button) => {
            const r = button.getBoundingClientRect();
            if (r.left < 0 || r.right > window.innerWidth) out += 1;
          });
          return JSON.stringify({ out: out, left: barRect.left, right: barRect.right,
                                  innerWidth: window.innerWidth });
        })()
      JS
      break if fit['out'].zero? && fit['left'] >= 0 && fit['right'] <= fit['innerWidth']

      sleep 0.05
    end

    expect(fit['out']).to be(0)
    expect(fit['left']).to be >= 0
    expect(fit['right']).to be <= fit['innerWidth']
  end

  it 'stays on screen when the caret is in a lower row of a tall table (anchored to the caret cell)' do
    visit note_path(note)
    editor.click
    install_fetch_tracker
    page.execute_script(
      "document.querySelector('.ProseMirror').editor.chain().focus()" \
      '.insertTable({ rows: 20, cols: 3, withHeaderRow: true }).run()'
    )
    wait_for_stored_state { stored_types == %w[table paragraph] }

    find('.ProseMirror table tbody tr:nth-child(17) td', match: :first).click
    wait_for_bar('visible', 'the bar did not appear in the lower row')

    fit = nil
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    loop do
      raise 'timed out waiting for the bar to stay inside the viewport' if deadline_passed?(deadline)

      fit = JSON.parse(page.evaluate_script(<<~JS))
        (() => {
          const bar = document.querySelector('.note-editor__table-controls').getBoundingClientRect();
          const cell = document.querySelector('.ProseMirror table tbody tr:nth-child(17) td')
            .getBoundingClientRect();
          return JSON.stringify({ top: bar.top, bottom: bar.bottom,
                                  innerHeight: window.innerHeight,
                                  overlapsActiveRow: bar.top < cell.bottom && bar.bottom > cell.top });
        })()
      JS
      break if fit['top'] >= 0 && fit['bottom'] <= fit['innerHeight']

      sleep 0.05
    end
    expect(fit['top']).to be >= 0
    expect(fit['bottom']).to be <= fit['innerHeight']
    expect(fit['overlapsActiveRow']).to be(false)
  end

  it 'stays inside a short viewport and keeps readable colors in light and dark themes' do
    insert_table
    wait_for_bar('visible', 'the bar did not appear')

    page.driver.browser.manage.window.resize_to(800, 413)
    fit = nil
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    loop do
      fit = JSON.parse(page.evaluate_script(<<~JS))
        (() => {
          const r = document.querySelector('.note-editor__table-controls').getBoundingClientRect();
          return JSON.stringify({ top: r.top, left: r.left, right: r.right, bottom: r.bottom,
                                  innerWidth: window.innerWidth, innerHeight: window.innerHeight });
        })()
      JS
      raise "the bar never fit the short viewport: #{fit}" if deadline_passed?(deadline)

      break if fit['top'] >= 0 && fit['left'] >= 0 && fit['bottom'] <= fit['innerHeight'] &&
               fit['right'] <= fit['innerWidth']

      sleep 0.05
    end

    surfaces = {}
    %w[light dark].each do |theme|
      page.execute_script("document.documentElement.setAttribute('data-theme', '#{theme}')")
      style = JSON.parse(page.evaluate_script(<<~JS))
        (() => {
          const bar = document.querySelector('.note-editor__table-controls');
          const barStyle = getComputedStyle(bar);
          const btn = bar.querySelector('button');
          return JSON.stringify({
            surface: barStyle.backgroundColor, text: getComputedStyle(btn).color
          });
        })()
      JS
      expect(style['surface']).not_to eq('rgba(0, 0, 0, 0)')
      expect(style['text']).not_to eq('rgba(0, 0, 0, 0)')
      surfaces[theme] = style['surface']
    end
    # The theme tokens really flip: dark and light surfaces are different.
    expect(surfaces['light']).not_to eq(surfaces['dark'])
  end

  it 'leaves no stale bar or duplicated controls behind after Turbo navigation' do
    create(:note, folder: folder, title: 'Otra nota')
    marker_table
    wait_for_bar('visible', 'the bar did not appear')

    find('.note__link', text: 'Otra nota').click
    expect(page).to have_selector('.note-editor__document .ProseMirror')
    expect(page).to have_selector('.note-editor__table-controls', visible: :all, count: 1)
    expect(bar_visibility).to eq('hidden')
  end

  # PARITY guard: a whole table session driven through the CONTROLS — the
  # saved document must be ACCEPTED and stored (a 422 would leave the old
  # body and fail), and it must survive a reload.
  it 'stores a bar-driven session (add row, add column, type, delete column) and it survives a reload' do
    visit note_path(note)
    editor.click
    install_fetch_tracker
    run_via_enter('/tabla')

    run_control('Agregar fila abajo')
    editor.send_keys('Nueva')
    wait_for_stored_state { cell_text(0, 0) == 'Nueva' }

    run_control('Agregar columna a la derecha')
    editor.send_keys(:tab, 'Col2')
    wait_for_stored_state { cell_text(0, 1) == 'Col2' }

    run_control('Eliminar columna') # the caret is in the new column's cell
    wait_for_stored_state { cell_text(0, 1) == '' }

    editor.send_keys('!')
    wait_for_stored_state { cell_text(0, 1) == '!' }
    expect(rows.count).to eq(4)
    expect(page).to have_selector('.note-editor__save-status', text: 'Guardado')
    expect(page).to have_no_selector('.note-editor__save-status--error')

    visit note_path(note)
    expect(page).to have_selector('.ProseMirror table th', count: 3)
    expect(page).to have_selector('.ProseMirror table td', count: 9)
    expect(page).to have_selector('.ProseMirror table', text: 'Nueva')
    expect(page).to have_selector('.ProseMirror table', text: '!')
  end

  # --- helpers ---------------------------------------------------------------

  def insert_table
    visit note_path(note)
    editor.click
    install_fetch_tracker
    run_via_enter('/tabla')
    wait_for_stored_state { stored_types == %w[table paragraph] }
  end

  # A table of a given shape (no header row) via Tiptap's own command — the
  # /tabla command always inserts 3x3, the disabled-state example needs
  # 1-row and 1-column tables. A FRESH note per call: the document the
  # table lands in must be empty.
  def insert_shape(rows_count, cols_count)
    shape_note = create(:note, folder: folder, title: 'Forma de prueba')
    visit note_path(shape_note)
    find('.note-editor__document .ProseMirror').click
    install_fetch_tracker
    page.execute_script(
      "document.querySelector('.ProseMirror').editor.chain().focus()" \
      ".insertTable({ rows: #{rows_count}, cols: #{cols_count}, withHeaderRow: false }).run()"
    )
    wait_for_types(shape_note, %w[table paragraph], 'the inserted shape was not stored')
  end

  # A 3x3 table with a header row and 'B' typed in the first BODY cell
  # (row 1, col 1); the caret rests collapsed at the end of that text.
  def marker_table
    insert_table
    editor.send_keys(:tab, :tab, :tab, :tab, 'B') # (0,0) → (1,1)
    wait_for_stored_state { cell_text(1, 1) == 'B' }
  end

  def run_via_enter(query)
    editor.send_keys(query)
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:enter)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
  end

  def run_control(title)
    find("button[title='#{title}']").click
  end

  def bar_visibility
    page.evaluate_script(
      "getComputedStyle(document.querySelector('.note-editor__table-controls')).visibility"
    )
  end

  # The platform-aware key label the JS hint must show (the suite runs on
  # the local machine — a Mac gets "⌘⌥T", other platforms "Ctrl+Alt+T").
  def expected_key_hint
    platform = page.evaluate_script(
      'navigator.userAgentData ? navigator.userAgentData.platform : navigator.platform'
    )
    /mac/i.match?(platform) ? 'Tabla · ⌘⌥T' : 'Tabla · Ctrl+Alt+T'
  end

  # A STORED document that starts with a table (2 columns, header row) —
  # exactly the shape the editor serializes and the validator accepts.
  # rubocop:disable Metrics/MethodLength -- literal JSON shape, test-only
  def stored_table_document
    cell = lambda do |type|
      { 'type' => type, 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
        'content' => [{ 'type' => 'paragraph' }] }
    end
    { 'type' => 'doc', 'content' => [
      { 'type' => 'table', 'content' => [
        { 'type' => 'tableRow', 'content' => [cell.call('tableHeader'), cell.call('tableHeader')] },
        { 'type' => 'tableRow', 'content' => [cell.call('tableCell'), cell.call('tableCell')] }
      ] },
      { 'type' => 'paragraph' }
    ] }
  end
  # rubocop:enable Metrics/MethodLength

  def wait_for_bar(visible, message)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    loop do
      raise message if deadline_passed?(deadline)

      return if bar_visibility == visible

      sleep 0.05
    end
  end

  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  def wait_for_active_element(selector, message)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    state = nil
    loop do
      state = JSON.parse(page.evaluate_script(<<~JS))
        (() => {
          const bar = document.querySelector('.note-editor__table-controls');
          return JSON.stringify({
            active: document.activeElement && (document.activeElement.title || document.activeElement.className),
            visibility: bar && getComputedStyle(bar).visibility,
            editorFocused: document.querySelector('.ProseMirror').editor.isFocused
          });
        })()
      JS
      return if page.evaluate_script(
        "document.activeElement && document.activeElement.matches(#{selector.inspect})"
      )

      raise "#{message} (last state: #{state})" if deadline_passed?(deadline)

      sleep 0.05
    end
  end
  # rubocop:enable Metrics/MethodLength

  def document_geometry
    JSON.parse(page.evaluate_script(<<~JS))
      (() => {
        const doc = document.querySelector('.note-editor__document').getBoundingClientRect();
        return JSON.stringify({ docTop: doc.top, docHeight: doc.height });
      })()
    JS
  end

  # Selection state right now: collapsed and inside a table cell? (the bar
  # hides the moment the caret leaves every cell).
  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  def caret_state
    JSON.parse(page.evaluate_script(<<~JS))
      (() => {
        const ed = document.querySelector('.ProseMirror').editor;
        const { $from } = ed.state.selection;
        let inCell = false;
        for (let depth = $from.depth; depth > 0; depth -= 1) {
          const name = $from.node(depth).type.name;
          if (name === 'tableCell' || name === 'tableHeader') { inCell = true; break; }
        }
        return JSON.stringify({ empty: ed.state.selection.empty, inCell: inCell });
      })()
    JS
  end
  # rubocop:enable Metrics/MethodLength

  # Polls the STORED document of `target_note` until its top-level node
  # types equal `expected` (deadline loop between Selenium calls).
  def wait_for_types(target_note, expected, message)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 8
    loop do
      raise message if deadline_passed?(deadline)

      return if target_note.reload.body['content'].to_a.pluck('type') == expected

      sleep 0.05
    end
  end

  # Loops (only on real fetches, no fixed sleeps) until the STORED document
  # satisfies the block; the deadline is checked BETWEEN Selenium calls and
  # a timeout RAISES with a clear message.
  def wait_for_stored_state
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 8
    loop do
      raise 'timed out waiting for the stored document state' if deadline_passed?(deadline)

      install_fetch_tracker
      fetches_before = page.evaluate_script('window.__fetchTracker.started')
      wait_for_fetch_settle(fetches_before)
      return if yield
    end
  end

  def body
    note.reload.body
  end

  def stored_types
    body['content'].to_a.pluck('type')
  end

  def node_text_at(index)
    texts = []
    collect = lambda do |node|
      texts << node['text'] if node['text']
      node['content']&.each { |child| collect.call(child) }
    end
    collect.call(body.dig('content', index) || {})
    texts.join
  end

  def rows
    table_node&.dig('content') || []
  end

  def table_node
    body['content'].to_a.find { |node| node['type'] == 'table' }
  end

  def cell_types_of(row)
    rows.dig(row, 'content')&.map { |cell| cell['type'] } || []
  end

  def cell_paragraph_texts(row, col)
    cell = rows.dig(row, 'content', col) || {}
    (cell['content'] || []).map do |paragraph|
      (paragraph['content'] || []).map { |text| text['text'] }.join
    end
  end

  def cell_text(row, col)
    cell_paragraph_texts(row, col).join
  end
end
