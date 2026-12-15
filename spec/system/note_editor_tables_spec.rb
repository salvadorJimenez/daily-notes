# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T5a (S4, S6): the `/tabla` command, the table nodes,
# the Tab/Shift-Tab cell navigation and the table look. Real browser driver
# (selenium_chrome_headless): the slash menu, cell navigation and the
# debounced autosave are real DOM/JS interactions a :rack_test driver
# cannot exercise. Every example asserts the STORED `Note#body` (a 422
# would leave the body unchanged and fail) — the debounced save is awaited
# with the shared fetch-settle helpers, deadline loops that RAISE on
# timeout (never Timeout.timeout, no fixed sleeps), same pattern as
# note_editor_lists_spec.rb.
RSpec.describe 'Note editor tables (continuous-editor T5a)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let(:editor) { find('.note-editor__document .ProseMirror') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  it 'inserts a 3x3 table with a header row from /tabla in an empty paragraph' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/tabla')
    wait_for_stored_state { stored_types == %w[table paragraph] }
    expect(stored_types).to eq(%w[table paragraph])
    expect(rows.count).to eq(3)
    expect(cell_types_of(0)).to eq(%w[tableHeader tableHeader tableHeader])
    expect(cell_types_of(1)).to eq(%w[tableCell tableCell tableCell])
    expect(cell_types_of(2)).to eq(%w[tableCell tableCell tableCell])
    # Every cell holds exactly one (empty) paragraph, exactly like the
    # editor serializes an untouched table.
    expect(rows.flat_map { |row| row['content'] }.map { |cell| cell['content'].length }).to eq(Array.new(9, 1))
    expect(cell_attrs(0, 0)).to eq('colspan' => 1, 'rowspan' => 1, 'colwidth' => nil)
    expect(caret_in_table).to eq(
      'empty' => true, 'cellType' => 'tableHeader', 'firstCell' => true, 'firstRow' => true
    )
  end

  it 'inserts the table AFTER a block that already has text, keeping the text above' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    editor.send_keys('Hola')
    run_command_here('/tabla')
    wait_for_stored_state { stored_types == %w[paragraph table paragraph] }
    expect(stored_types).to eq(%w[paragraph table paragraph])
    expect(node_text_at(0)).to eq('Hola ')
  end

  it 'inserts the table after a heading and keeps the heading text above' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/h1')
    editor.send_keys('Titulo')
    run_command_here('/tabla')
    wait_for_stored_state { stored_types == %w[heading table paragraph] }
    expect(stored_types).to eq(%w[heading table paragraph])
    expect(node_text_at(0)).to eq('Titulo ')
    expect(body.dig('content', 0, 'attrs', 'level')).to eq(1)
  end

  it 'inserts the table after a list item, lifting the item out of the list' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/lista')
    editor.send_keys('Punto')
    run_command_here('/tabla')
    wait_for_stored_state { stored_types == %w[paragraph table paragraph] }
    expect(stored_types).to eq(%w[paragraph table paragraph])
    expect(node_text_at(0)).to eq('Punto ')
  end

  it 'stores typed text in the right cell when Tab moves to the next cell' do
    insert_table
    editor.send_keys('Uno')
    wait_for_stored_state { cell_text(0, 0) == 'Uno' }

    editor.send_keys(:tab, 'Dos')
    wait_for_stored_state { cell_text(0, 1) == 'Dos' }

    expect(cell_text(0, 0)).to eq('Uno')
    expect(cell_text(0, 1)).to eq('Dos')
  end

  it 'adds a row when Tab is pressed in the last cell' do
    insert_table
    8.times { editor.send_keys(:tab) } # caret into the LAST cell (row 3, col 3)
    editor.send_keys(:tab)             # Tiptap default: Tab there adds a row

    wait_for_stored_state { rows.count == 4 }
    expect(rows.count).to eq(4)

    editor.send_keys('Nuevo')
    wait_for_stored_state { cell_text(3, 0) == 'Nuevo' }
    expect(cell_text(3, 0)).to eq('Nuevo')
  end

  it 'moves back to the previous cell with Shift-Tab' do
    insert_table
    editor.send_keys(:tab, 'B')
    wait_for_stored_state { cell_text(0, 1) == 'B' }

    editor.send_keys(%i[shift tab], 'A')
    wait_for_stored_state { cell_text(0, 0) == 'A' }

    expect(cell_text(0, 0)).to eq('A')
    expect(cell_text(0, 1)).to eq('B')
  end

  it 'keeps Enter inside the cell: a second paragraph in the SAME cell' do
    insert_table
    editor.send_keys('Uno', :enter, 'Dos')
    wait_for_stored_state { cell_paragraph_texts(0, 0) == %w[Uno Dos] }

    expect(cell_paragraph_texts(0, 0)).to eq(%w[Uno Dos])
    expect(cell_paragraph_texts(0, 1)).to eq([''])
  end

  it 'does not open the / menu inside a table cell' do
    insert_table
    editor.send_keys(' /')
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)

    editor.send_keys(:enter)
    wait_for_stored_state { cell_text(0, 0).delete("\n") == ' /' }
    # The Enter must not have run any command: the typed text stays (split
    # into the two paragraphs a cell may hold) and no new block type
    # appeared in the document.
    expect(stored_types).to eq(%w[table paragraph])
    expect(cell_text(0, 0).delete("\n")).to eq(' /')
  end

  it 'disables the heading buttons in a cell while Negrita works and stores the mark' do
    insert_table
    editor.send_keys('Hola')
    4.times { editor.send_keys(%i[shift arrow_left]) }
    expect(page).to have_selector('.note-editor__bubble-menu', visible: :visible)
    expect(find('button[title="Título 1"]')[:disabled]).to eq('true')
    expect(find('button[title="Negrita"]')[:disabled]).to eq('false')

    find('button[title="Negrita"]').click
    wait_for_stored_state { cell_has_mark?(0, 0, 'bold') }
    expect(cell_has_mark?(0, 0, 'bold')).to be(true)
    expect(cell_text(0, 0)).to eq('Hola')
  end

  it 'styles the table: collapsed borders, distinct header background, padding, min cell width' do
    insert_table
    computed = JSON.parse(page.evaluate_script(<<~JS))
      (() => {
        const table = document.querySelector('.ProseMirror table');
        const th = table.querySelector('th');
        const td = table.querySelector('td');
        const thStyle = getComputedStyle(th);
        const tdStyle = getComputedStyle(td);
        return JSON.stringify({
          borderCollapse: getComputedStyle(table).borderCollapse,
          thPaddingTop: thStyle.paddingTop,
          thPaddingLeft: thStyle.paddingLeft,
          tdPaddingTop: tdStyle.paddingTop,
          thBackground: thStyle.backgroundColor,
          tdBackground: tdStyle.backgroundColor,
          thFontWeight: thStyle.fontWeight,
          tdBorderTopWidth: tdStyle.borderTopWidth,
          tdBorderRightWidth: tdStyle.borderRightWidth
        });
      })()
    JS

    expect(computed['borderCollapse']).to eq('collapse')
    expect(computed['thPaddingTop'].to_i).to be > 0
    expect(computed['thPaddingLeft'].to_i).to be > 0
    expect(computed['tdPaddingTop'].to_i).to be > 0
    expect(computed['thBackground']).not_to eq('rgba(0, 0, 0, 0)')
    expect(computed['thBackground']).not_to eq(computed['tdBackground'])
    expect(computed['thFontWeight']).to eq('700')
    expect(computed['tdBorderTopWidth']).not_to eq('0px')
    expect(computed['tdBorderRightWidth']).not_to eq('0px')

    # The selected-cell highlight (prosemirror-tables adds .selectedCell).
    page.execute_script(<<~JS)
      (() => {
        const ed = document.querySelector('.ProseMirror').editor;
        const positions = [];
        ed.state.doc.descendants((node, pos) => {
          if (node.type.name === 'tableHeader') positions.push(pos);
          return positions.length < 2;
        });
        ed.commands.setCellSelection({ anchorCell: positions[0], headCell: positions[1] });
      })()
    JS
    expect(page).to have_selector('.ProseMirror .selectedCell')
    shadow = page.evaluate_script(
      "getComputedStyle(document.querySelector('.ProseMirror .selectedCell')).boxShadow"
    )
    expect(shadow).not_to eq('none')
  end

  it 'keeps a wide table inside the editor width, scrolling within its wrapper' do
    visit note_path(note)
    editor.click
    page.execute_script(<<~JS)
      (() => {
        const ed = document.querySelector('.ProseMirror').editor;
        ed.chain().focus().insertTable({ rows: 2, cols: 10, withHeaderRow: false }).run();
      })()
    JS
    geometry = JSON.parse(page.evaluate_script(<<~JS))
      (() => {
        const pm = document.querySelector('.ProseMirror');
        const wrapper = pm.querySelector('.tableWrapper');
        const table = wrapper.querySelector('table');
        const before = wrapper.scrollLeft;
        wrapper.scrollLeft = 100;
        return JSON.stringify({
          pmWidth: pm.getBoundingClientRect().width,
          wrapperWidth: wrapper.getBoundingClientRect().width,
          wrapperScrollWidth: wrapper.scrollWidth,
          cellMinWidth: table.querySelector('td').getBoundingClientRect().width,
          scrolled: wrapper.scrollLeft
        });
      })()
    JS

    # The wrapper never overflows the editor; the TABLE overflows the
    # wrapper and scrolls INSIDE it.
    expect(geometry['wrapperWidth']).to be <= geometry['pmWidth'] + 1
    expect(geometry['wrapperScrollWidth']).to be > geometry['wrapperWidth']
    # The configured minimum cell width holds even in a 10-column table.
    expect(geometry['cellMinWidth']).to be >= 96
    expect(geometry['scrolled']).to be > 0
  end

  it 'removes an inserted table with a single undo step' do
    insert_table
    wait_for_stored_state { stored_types == %w[table paragraph] }

    editor.send_keys([:control, 'z'])
    editor.send_keys([:meta, 'z'])
    wait_for_stored_state { stored_types == %w[paragraph] }
    expect(stored_types).to eq(%w[paragraph])
  end

  # PARITY guard: a whole table session driven through the real keyboard
  # and the floating bar — the saved document must be ACCEPTED and stored
  # (a 422 would leave the old body and fail these assertions), and it
  # must survive a reload.
  it 'stores a full table session and it survives a reload' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/tabla')
    editor.send_keys('Uno', :tab, 'Dos', :tab)
    7.times { editor.send_keys(:tab) } # to the last cell, then Tab adds a row
    editor.send_keys('Fila')
    4.times { editor.send_keys(%i[shift arrow_left]) }
    find('button[title="Negrita"]').click

    wait_for_stored_state { parity_document_stored? }
    expect(parity_document_stored?).to be(true)
    expect(page).to have_selector('.note-editor__save-status', text: 'Guardado')
    expect(page).to have_no_selector('.note-editor__save-status--error')

    visit note_path(note)
    expect(page).to have_selector('.ProseMirror table th', count: 3)
    expect(page).to have_selector('.ProseMirror table td', count: 9)
    expect(page).to have_selector('.ProseMirror table', text: 'Uno')
    expect(page).to have_selector('.ProseMirror table strong', text: 'Fila')
  end

  # --- helpers ---------------------------------------------------------------

  def insert_table
    visit note_path(note)
    editor.click
    install_fetch_tracker
    run_via_enter('/tabla')
    wait_for_stored_state { stored_types == %w[table paragraph] }
  end

  def run_via_enter(query)
    editor.send_keys(query)
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:enter)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
  end

  def run_command_here(query)
    editor.send_keys(" #{query}")
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:enter)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
  end

  # Loops (only on real fetches, no fixed sleeps) until the STORED document
  # satisfies the block; the deadline is checked BETWEEN Selenium calls and
  # a timeout RAISES with a clear message (a swallowed timeout made waits
  # vacuous once — see continuous-editor L12).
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
    body['content'].to_a.map { |node| node['type'] }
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

  def cell_at(row, col)
    rows.dig(row, 'content', col) || {}
  end

  def cell_types_of(row)
    rows.dig(row, 'content')&.map { |cell| cell['type'] } || []
  end

  def cell_attrs(row, col)
    cell_at(row, col)['attrs']
  end

  def cell_paragraph_texts(row, col)
    (cell_at(row, col)['content'] || []).map do |paragraph|
      (paragraph['content'] || []).map { |text| text['text'] }.join
    end
  end

  def cell_text(row, col)
    cell_paragraph_texts(row, col).join("\n")
  end

  def cell_has_mark?(row, col, type)
    (cell_at(row, col)['content'] || []).any? do |paragraph|
      (paragraph['content'] || []).any? { |text| (text['marks'] || []).any? { |mark| mark['type'] == type } }
    end
  end

  def parity_document_stored?
    cell_text(0, 0) == 'Uno' && cell_text(0, 1) == 'Dos' && rows.count == 4 &&
      cell_paragraph_texts(3, 0) == %w[Fila] && cell_has_mark?(3, 0, 'bold')
  end

  # Where the caret rests after an insertion: collapsed, inside the FIRST
  # cell of the FIRST row (walked up from the selection so empty paragraphs
  # do not change the depths).
  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  def caret_in_table
    JSON.parse(page.evaluate_script(<<~JS))
      (() => {
        const $from = document.querySelector('.ProseMirror').editor.state.selection.$from;
        let depth = $from.depth;
        let cell = null;
        let row = null;
        let table = null;
        for (; depth > 0; depth -= 1) {
          const node = $from.node(depth);
          if (!cell && (node.type.name === 'tableCell' || node.type.name === 'tableHeader')) cell = node;
          else if (cell && !row && node.type.name === 'tableRow') row = node;
          else if (row && !table && node.type.name === 'table') table = node;
        }
        return JSON.stringify({
          empty: document.querySelector('.ProseMirror').editor.state.selection.empty,
          cellType: cell && cell.type.name,
          firstCell: !!(cell && row && row.child(0) === cell),
          firstRow: !!(row && table && table.child(0) === row)
        });
      })()
    JS
  end
  # rubocop:enable Metrics/MethodLength

  # --- Verification round 2 (D1-D6) ------------------------------------------

  # D1: the empty paragraph after a table is an INVARIANT of the document,
  # not something /tabla adds once: whenever the LAST node of the document
  # is a table, the editor keeps a trailing paragraph below it, so there is
  # always a place for the caret and typing below the table (the drop/gap
  # cursors are disabled and a document ending in a table has none).
  describe 'trailing paragraph invariant (D1)' do
    def stored_header_cell
      { 'type' => 'tableHeader', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
        'content' => [{ 'type' => 'paragraph' }] }
    end

    def stored_body_cell
      { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
        'content' => [{ 'type' => 'paragraph' }] }
    end

    def stored_three_by_three_table
      row = ->(*cells) { { 'type' => 'tableRow', 'content' => cells } }

      { 'type' => 'table', 'content' => [
        row.call(stored_header_cell, stored_header_cell, stored_header_cell),
        row.call(stored_body_cell, stored_body_cell, stored_body_cell),
        row.call(stored_body_cell, stored_body_cell, stored_body_cell)
      ] }
    end

    it 'keeps the paragraph after Backspace in it and stores typing below the table' do
      insert_table
      move_caret_below_table
      editor.send_keys(:backspace)
      # The paragraph must SURVIVE the Backspace (the poll compares the
      # STORED document, so a save that lost it fails the wait).
      wait_for_stored_types(%w[table paragraph], 'the trailing paragraph did not survive Backspace')
      expect(stored_types).to eq(%w[table paragraph])

      editor.send_keys('W')
      wait_for_stored_state { node_text_at(1) == 'W' }
      expect(node_text_at(1)).to eq('W')
    end

    it 'appends a paragraph after a table pasted at the end of the document' do
      insert_table
      move_caret_below_table
      paste_html('<table><tbody><tr><td>pegada</td></tr></tbody></table>')
      wait_for_stored_types(%w[table table paragraph], 'the pasted table was left as the last node')
      expect(stored_types).to eq(%w[table table paragraph])
      expect(node_text_at(1)).to eq('pegada')
    end

    it 'lands the caret in the trailing paragraph after ArrowDown from the last cell' do
      insert_table
      8.times { editor.send_keys(:tab) } # caret into the LAST cell
      editor.send_keys(:arrow_down)
      editor.send_keys('W')
      wait_for_stored_state { stored_types == %w[table paragraph] && node_text_at(1) == 'W' }
      expect(node_text_at(1)).to eq('W')
      expect(cell_text(2, 2)).to eq('')
    end

    it 'gives a LOADED document ending in a table its trailing paragraph' do
      note.update!(body: { 'type' => 'doc', 'content' => [stored_three_by_three_table] })
      visit note_path(note)
      wait_for_stored_types(%w[table paragraph], 'the loaded table got no trailing paragraph')

      page.execute_script('document.querySelector(".ProseMirror").editor.commands.focus("end")')
      editor.send_keys('X')
      wait_for_stored_state { node_text_at(1) == 'X' }
      expect(page).to have_no_selector('.note-editor__save-status--error')
      expect(page).to have_selector('.note-editor__save-status', text: 'Guardado')
    end
  end

  # D2 (owner-level rule: after any navigation command, typing must never
  # silently replace the user's text): Tab/Shift-Tab select the destination
  # cell's whole content by default, so the next key typed REPLACED its
  # text. The caret must rest COLLAPSED at the END of the destination
  # cell's text after every cell navigation.
  describe 'cell navigation keeps the caret collapsed (D2)' do
    it 'appends when typing after Tab and after Shift-Tab (never replaces)' do
      insert_table
      editor.send_keys('uno')
      wait_for_stored_state { cell_text(0, 0) == 'uno' }

      editor.send_keys(:tab)
      wait_for_caret_collapsed_in_cell
      editor.send_keys('dos')
      wait_for_stored_state { cell_text(0, 1) == 'dos' }

      editor.send_keys(%i[shift tab])
      wait_for_caret_collapsed_in_cell
      editor.send_keys('X')
      wait_for_stored_state { cell_text(0, 0) == 'unoX' }

      expect(cell_text(0, 0)).to eq('unoX')
      expect(cell_text(0, 1)).to eq('dos')
      expect(cell_text(0, 2)).to eq('')
    end

    it 'appends when typing after revisiting a non-empty cell with Tab' do
      insert_table
      editor.send_keys('uno', :tab, 'dos')
      wait_for_stored_state { cell_text(0, 1) == 'dos' }

      editor.send_keys(%i[shift tab], :tab)
      wait_for_caret_collapsed_in_cell
      editor.send_keys('!')
      wait_for_stored_state { cell_text(0, 1) == 'dos!' }

      expect(cell_text(0, 1)).to eq('dos!')
      expect(cell_text(0, 0)).to eq('uno')
    end
  end

  # D3: a pasted hostile table must never make the note stop saving — the
  # editor clamps pasted colspan/rowspan/colwidth to EXACTLY what the
  # server's CellAttrs module accepts (the server stays strict).
  describe 'pasted hostile table attributes keep the note saving (D3)' do
    [
      ['a colspan of 0', '<table><tbody><tr><td colspan="0">a</td><td>b</td></tr></tbody></table>',
       { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil }],
      ['a rowspan of 0', '<table><tbody><tr><td rowspan="0">a</td><td>b</td></tr></tbody></table>',
       { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil }],
      ['a colspan of 60', '<table><tbody><tr><td colspan="60">a</td><td>b</td></tr></tbody></table>',
       { 'colspan' => 50, 'rowspan' => 1, 'colwidth' => nil }],
      ['a colwidth of 5000', '<table><tbody><tr><td colwidth="5000">a</td></tr></tbody></table>',
       { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => [4000] }],
      ['a <col width="auto">',
       '<table><colgroup><col width="auto"></colgroup><tbody><tr><td>a</td></tr></tbody></table>',
       { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil }]
    ].each do |label, html, expected_attrs|
      it "clamps #{label} and the note keeps saving" do
        insert_table
        move_caret_below_table
        paste_html(html)
        wait_for_stored_types(%w[table table paragraph], 'the pasted table was not stored')

        pasted = body['content'][1]
        expect(pasted['content'][0]['content'][0]['attrs']).to eq(expected_attrs)

        # The note must KEEP SAVING: a character typed afterwards is stored
        # and no error status shows. prosemirror-tables' paste handler
        # leaves the caret inside the pasted table's last cell, so the
        # caret is placed at the document's end first (collapsed — the
        # typed X then appends BELOW the tables, never replacing text).
        page.execute_script('document.querySelector(".ProseMirror").editor.commands.focus("end")')
        editor.send_keys('X')
        wait_for_stored_state { doc_texts.include?('X') }
        expect(page).to have_no_selector('.note-editor__save-status--error')
        expect(page).to have_selector('.note-editor__save-status', text: 'Guardado')
      end
    end
  end

  # D4: the /tabla cleanup must never delete the user's OWN empty
  # paragraphs — only shapes the insertion itself created may be touched.
  it 'keeps the user\'s own empty paragraph below the insertion point (D4)' do
    visit note_path(note)
    editor.click
    install_fetch_tracker
    editor.send_keys('Hola', :enter, :enter, 'Mundo') # [Hola, "", Mundo]
    wait_for_stored_state { stored_types == %w[paragraph paragraph paragraph] }

    find('.ProseMirror p', text: 'Hola').click # caret back into the first block
    run_command_here('/tabla')

    wait_for_stored_state { stored_types == %w[paragraph table paragraph paragraph] }
    expect(stored_types).to eq(%w[paragraph table paragraph paragraph])
    expect(node_text_at(0)).to eq('Hola ')
    expect(node_text_at(2)).to eq('')
    expect(node_text_at(3)).to eq('Mundo')
  end

  # D5: with the gap cursor enabled the user can place the caret before a
  # table with the arrow keys and type there — a table that is the FIRST
  # node of the document (the common /tabla-in-an-empty-first-block case)
  # must not be a trap.
  describe 'gap cursor around tables (D5)' do
    it 'shows a visible gap cursor above the table and typing creates a paragraph there' do
      insert_table
      editor.send_keys(:arrow_up)
      expect(page).to have_selector('.ProseMirror-gapcursor', visible: :all)

      style = JSON.parse(page.evaluate_script(<<~JS))
        (() => {
          const style = getComputedStyle(document.querySelector('.ProseMirror-gapcursor'), '::after');
          return JSON.stringify({ width: style.borderRightWidth, color: style.borderRightColor });
        })()
      JS
      expect(style['width']).to eq('1px')
      expect(style['color']).not_to eq('rgba(0, 0, 0, 0)')

      editor.send_keys('Encima')
      wait_for_stored_state { stored_types == %w[paragraph table paragraph] && node_text_at(0) == 'Encima' }
      expect(stored_types).to eq(%w[paragraph table paragraph])
      expect(node_text_at(0)).to eq('Encima')
      expect(page).to have_no_selector('.note-editor__save-status--error')
    end
  end

  # D6: the paragraph-only cell content rule is schema-pinned but nothing
  # asserted it: every block conversion must be impossible inside a cell.
  describe 'cells hold paragraphs only (D6)' do
    it 'offers no block conversion inside a cell (schema pins the paragraph-only content)' do
      insert_table
      editor.send_keys('Hola')
      capabilities = JSON.parse(page.evaluate_script(<<~JS))
        (() => {
          const ed = document.querySelector('.ProseMirror').editor;
          return JSON.stringify({
            bulletList: ed.can().toggleBulletList(),
            codeBlock: ed.can().toggleCodeBlock(),
            heading1: ed.can().toggleHeading({ level: 1 })
          });
        })()
      JS

      expect(capabilities['bulletList']).to be(false)
      expect(capabilities['codeBlock']).to be(false)
      expect(capabilities['heading1']).to be(false)
    end

    # D6a: standard ProseMirror behavior, DOCUMENTED (not blessed): the
    # first Backspace only SELECTS the table (no silent data loss — the
    # stored document is unchanged), the second one deletes it and undo
    # recovers it.
    it 'first Backspace at the start of a paragraph below a table only selects, undo recovers' do
      insert_table
      move_caret_below_table
      editor.send_keys('W')
      wait_for_stored_state { node_text_at(1) == 'W' }

      page.execute_script(<<~JS)
        (() => {
          const ed = document.querySelector('.ProseMirror').editor;
          const doc = ed.state.doc;
          ed.commands.setTextSelection(doc.content.size - doc.lastChild.nodeSize + 1);
        })()
      JS
      editor.send_keys(:backspace)

      wait_for_stored_types(%w[table paragraph], 'the first Backspace deleted data silently')
      expect(stored_types).to eq(%w[table paragraph])
      expect(node_text_at(1)).to eq('W')

      editor.send_keys(:backspace)
      wait_for_stored_state { stored_types == %w[paragraph] }
      editor.send_keys([:meta, 'z']) # chromedriver maps Meta to Mod on macOS and Linux: one undo
      wait_for_stored_state { stored_types == %w[table paragraph] }
      expect(node_text_at(1)).to eq('W')
    end
  end

  # --- round-2 helpers --------------------------------------------------------

  # From the first cell, ArrowDown walks OUT of the table into the trailing
  # paragraph (row by row: the /tabla table has 3 rows); the poll asserts
  # the caret really is inside the document's last paragraph before the
  # caller types or pastes.
  def move_caret_below_table
    3.times { editor.send_keys(:arrow_down) }
    wait_for_caret_below_table
  end

  # rubocop:disable Metrics/MethodLength -- deadline loop, test-only
  def wait_for_caret_below_table
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    loop do
      raise 'timed out waiting for the caret to leave the table' if deadline_passed?(deadline)

      state = JSON.parse(page.evaluate_script(<<~JS))
        (() => {
          const ed = document.querySelector('.ProseMirror').editor;
          const { $from } = ed.state.selection;
          const doc = ed.state.doc;
          return JSON.stringify({
            inLastParagraph: doc.lastChild.type.name === 'paragraph' && $from.parent === doc.lastChild
          });
        })()
      JS
      return if state['inLastParagraph']

      sleep 0.05
    end
  end
  # rubocop:enable Metrics/MethodLength

  # Polls the STORED document until its top-level node types equal
  # `expected` (a save may legitimately not fire when the document did not
  # change; the assertion after the wait carries the example).
  def wait_for_stored_types(expected, message)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 8
    loop do
      raise message if deadline_passed?(deadline)
      return true if note.reload.body['content'].to_a.pluck('type') == expected

      sleep 0.05
    end
  end

  # All inline text of the stored document, in order.
  def doc_texts
    walk = lambda do |node, acc|
      acc << node['text'] if node['text']
      node['content']&.each { |child| walk.call(child, acc) }
      acc
    end
    walk.call(body, [])
  end

  def paste_html(html)
    page.execute_script(<<~JS, html)
      const [html] = arguments;
      const pm = document.querySelector('.ProseMirror');
      const transfer = new DataTransfer();
      transfer.setData('text/html', html);
      pm.dispatchEvent(new ClipboardEvent('paste', { clipboardData: transfer, bubbles: true, cancelable: true }));
    JS
  end

  # rubocop:disable Metrics/MethodLength -- deadline loop, test-only
  def wait_for_caret_collapsed_in_cell
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    loop do
      raise 'timed out waiting for a collapsed caret inside a cell' if deadline_passed?(deadline)

      state = JSON.parse(page.evaluate_script(<<~JS))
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
      return state if state['empty'] && state['inCell']

      sleep 0.05
    end
  end
  # rubocop:enable Metrics/MethodLength
end
