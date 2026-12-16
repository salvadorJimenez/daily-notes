# frozen_string_literal: true

require 'rails_helper'

# visual-improvements V5 (S5): the FIXED formatting toolbar right below the
# folder breadcrumb and above the title, plus the numbered list it exposes.
# Real browser driver (selenium_chrome_headless): clicks, Tab/Enter and
# computed geometry a :rack_test driver cannot exercise. The debounced save
# is shortened via the Stimulus values (data-editor-debounce-ms-value, like
# note_editor_autosave_spec.rb) and every stored-document assertion runs in
# a deadline loop that RAISES (never a fixed sleep, never a swallowed
# timeout).
TOOLBAR_GEOMETRY_JS = <<~JS
  (() => {
    const rect = (selector) => {
      const el = document.querySelector(selector)
      return el ? el.getBoundingClientRect() : null
    }
    const toolbar = rect('.note-editor__toolbar')
    const editorEl = document.querySelector('.note-editor')
    const editorRect = editorEl.getBoundingClientRect()
    return JSON.stringify({
      toolbarTop: toolbar?.top,
      toolbarBottom: toolbar?.bottom,
      toolbarLeft: toolbar?.left,
      toolbarRight: toolbar?.right,
      breadcrumbBottom: rect('.note-editor__breadcrumb')?.bottom,
      titleTop: rect('.note-editor__title')?.top,
      editorLeft: editorRect.left,
      editorRight: editorRect.right,
      offsetParent: document.querySelector('.note-editor__toolbar')?.offsetParent,
      scrollWidth: document.querySelector('.note-editor__toolbar')?.scrollWidth,
      clientWidth: document.querySelector('.note-editor__toolbar')?.clientWidth
    })
  })()
JS

RSpec.describe 'Note editor fixed toolbar (visual-improvements V5)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  after do
    page.driver.browser.manage.window.resize_to(1280, 800)
  rescue Capybara::NotSupportedByDriverError
    nil
  end

  it 'renders the toolbar below the breadcrumb, above the title, with the owner-chosen controls' do
    visit note_path(note)

    expect(page).to have_selector('.note-editor__toolbar[role="toolbar"][aria-label="Formato de texto"]')
    toolbar = find('.note-editor__toolbar')
    expect(toolbar['aria-label']).to eq('Formato de texto')
    expect(all('.note-editor__toolbar button[type="button"]').pluck('aria-label')).to eq(
      ['Negrita', 'Cursiva', 'Tachado', 'Lista con viñetas', 'Lista numerada', 'Lista de tareas']
    )
    expect(page).to have_selector('.note-editor__toolbar-style[aria-label="Estilo de texto"]')
    expect(find('.note-editor__toolbar-style').all('option').map(&:text))
      .to eq(['Normal', 'Título 1', 'Título 2', 'Título 3'])

    geometry = toolbar_and_neighbors_geometry
    # Below the breadcrumb, above the title, visible.
    expect(geometry['toolbarTop']).to be >= geometry['breadcrumbBottom'] - 1
    expect(geometry['toolbarBottom']).to be <= geometry['titleTop'] + 1
    expect(geometry['offsetParent']).not_to be_nil
  end

  it 'carries platform-aware shortcut hints in the titles' do
    visit note_path(note)

    hint = find('.note-editor__toolbar button[aria-label="Negrita"]')['title']
    mac = page.evaluate_script('/Mac|iPhone|iPad/.test(navigator.platform)')
    expect(hint).to eq("Negrita (#{mac ? '⌘B' : 'Ctrl+B'})")
    list_hint = find('.note-editor__toolbar button[aria-label="Lista numerada"]')['title']
    expect(list_hint).to eq(
      "Lista numerada (#{page.evaluate_script('/Mac|iPhone|iPad/.test(navigator.platform)') ? '⌘⇧7' : 'Ctrl+Shift+7'})"
    )
  end

  it 'clicking Negrita then typing stores bold text (the keystroke lands where expected)' do
    visit note_path(note)
    set_timings
    editor.click

    find('.note-editor__toolbar button[aria-label="Negrita"]').click
    editor.send_keys('Hola')

    wait_for_stored_state { stored_paragraph_text == 'Hola' }
    expect(stored_paragraph_text).to eq('Hola')
    expect(stored_first_marks).to eq(['bold'])
  end

  it 'clicking Lista numerada then typing + Enter stores a numbered list with a second item' do
    visit note_path(note)
    set_timings
    editor.click

    find('.note-editor__toolbar button[aria-label="Lista numerada"]').click
    editor.send_keys('Uno', :enter, 'Dos')

    wait_for_stored_state { stored_types == %w[orderedList] }
    expect(stored_types).to eq(%w[orderedList])
    expect(body.dig('content', 0, 'attrs')).to eq('start' => 1, 'type' => nil)
    expect(list_item_texts).to eq(%w[Uno Dos])
  end

  it 'clicking the list buttons stores bullet and checklist shapes; the style selector stores a heading' do
    visit note_path(note)
    set_timings
    editor.click

    find('.note-editor__toolbar button[aria-label="Lista con viñetas"]').click
    editor.send_keys('Punto', :enter, :enter)
    find('.note-editor__toolbar button[aria-label="Lista de tareas"]').click
    editor.send_keys('Tarea', :enter, :enter)

    wait_for_stored_state { stored_types == %w[bulletList taskList paragraph] }
    expect(stored_types).to eq(%w[bulletList taskList paragraph])
    expect(body.dig('content', 1, 'content', 0, 'attrs', 'checked')).to be(false)

    find('.note-editor__toolbar-style').select('Título 2')
    editor.send_keys('Seccion')

    wait_for_stored_state { stored_types == %w[bulletList taskList heading] }
    expect(stored_types).to eq(%w[bulletList taskList heading])
    expect(body.dig('content', 2, 'attrs', 'level')).to eq(2)
    expect(body.dig('content', 2, 'content', 0, 'text')).to eq('Seccion')
  end

  it 'the style selector returns a heading to Normal text' do
    note.update!(body: { 'type' => 'doc', 'content' => [heading('Intro', 1)] })
    visit note_path(note)
    set_timings
    editor.click

    expect(find('.note-editor__toolbar-style').value).to eq('1')
    find('.note-editor__toolbar-style').select('Normal')

    wait_for_stored_state { stored_types == %w[paragraph] }
    expect(stored_types).to eq(%w[paragraph])
  end

  it 'aria-pressed follows the active mark and toggles back off' do
    visit note_path(note)
    set_timings
    editor = self.editor
    editor.send_keys('Hola')
    select_backwards(editor, 4)

    button = find('.note-editor__toolbar button[aria-label="Negrita"]')
    expect(button['aria-pressed']).to eq('false')
    button.click
    expect(button['aria-pressed']).to eq('true')

    wait_for_stored_state { stored_first_marks == ['bold'] }
    expect(stored_first_marks).to eq(['bold'])

    button.click
    expect(button['aria-pressed']).to eq('false')

    wait_for_stored_state { stored_first_marks.empty? }
    expect(stored_first_marks).to be_empty
  end

  it 'the style selector reflects the block under the caret as it moves' do
    note.update!(body: { 'type' => 'doc', 'content' => [heading('Intro', 1), { 'type' => 'paragraph' }] })
    visit note_path(note)
    editor = self.editor

    editor.click
    expect(find('.note-editor__toolbar-style').value).to eq('1')

    # Move the caret DOWN into the paragraph below: the selector follows.
    editor.send_keys(:arrow_down)
    # The browser moves the caret natively and ProseMirror learns about it on
    # the async `selectionchange` event, so the selector is polled (a
    # deadline loop that RAISES) instead of read once.
    wait_until_toolbar('the selector to show Normal') { find('.note-editor__toolbar-style').value == 'paragraph' }
    expect(find('.note-editor__toolbar-style').value).to eq('paragraph')
  end

  it 'disables the block controls inside a code block (marks included) and inside a table cell (marks stay)' do
    visit note_path(note)
    editor = self.editor

    editor.send_keys('```', :space, 'codigo')
    wait_for_stored_state { stored_types == %w[codeBlock] }
    expect(find('.note-editor__toolbar-style')[:disabled]).to eq('true')
    expect(find('.note-editor__toolbar button[aria-label="Negrita"]')[:disabled]).to eq('true')
    expect(find('.note-editor__toolbar button[aria-label="Lista con viñetas"]')[:disabled]).to eq('true')
    expect(find('.note-editor__toolbar button[aria-label="Lista numerada"]')[:disabled]).to eq('true')
    expect(find('.note-editor__toolbar button[aria-label="Lista de tareas"]')[:disabled]).to eq('true')

    note.update!(body: table_body)
    visit note_path(note)
    find('.note-editor__document .ProseMirror td').click
    expect(find('.note-editor__toolbar-style')[:disabled]).to eq('true')
    expect(find('.note-editor__toolbar button[aria-label="Negrita"]')[:disabled]).to eq('false')
    expect(find('.note-editor__toolbar button[aria-label="Cursiva"]')[:disabled]).to eq('false')
    expect(find('.note-editor__toolbar button[aria-label="Lista con viñetas"]')[:disabled]).to eq('true')
    expect(find('.note-editor__toolbar button[aria-label="Lista numerada"]')[:disabled]).to eq('true')
    expect(find('.note-editor__toolbar button[aria-label="Lista de tareas"]')[:disabled]).to eq('true')
  end

  it 'stays inside its container at 600px and 1280px wide, with >= 28px hit areas' do
    visit note_path(note)
    editor.click

    [1280, 600].each do |width|
      page.driver.browser.manage.window.resize_to(width, 800)
      geometry = toolbar_and_neighbors_geometry
      # No horizontal overflow of the toolbar beyond the editor container,
      # and no internal horizontal scrolling (the controls wrap instead).
      expect(geometry['toolbarLeft']).to be >= geometry['editorLeft'] - 1
      expect(geometry['toolbarRight']).to be <= geometry['editorRight'] + 1
      expect(geometry['scrollWidth']).to be <= geometry['clientWidth']
      hit_areas.each do |size|
        expect(size['width']).to be >= 28
        expect(size['height']).to be >= 28
      end
    end
  end

  it 'is reachable and operable with the keyboard (Shift-Tab into the toolbar, Enter activates)' do
    visit note_path(note)
    set_timings
    editor.click
    editor.send_keys(%i[shift tab])

    # The caret never left the document; Shift-Tab moves the FOCUS to the
    # last toolbar control (roving over the Tab-reachable buttons).
    active_class = page.evaluate_script('document.activeElement.className')
    expect(active_class).to eq('note-editor__toolbar-btn')
    active_label = page.evaluate_script('document.activeElement.getAttribute("aria-label")')
    expect(active_label).to eq('Lista de tareas')

    page.execute_script('document.activeElement.click()')
    editor.send_keys('Tarea')

    wait_for_stored_state { stored_types == %w[taskList] }
    expect(stored_types).to eq(%w[taskList])
  end

  it 'keeps the floating selection bar working: it still bolds a selection (preservation)' do
    visit note_path(note)
    set_timings
    editor = self.editor
    editor.send_keys('Hola mundo')
    select_backwards(editor, 4)
    expect(page).to have_selector('.note-editor__bubble-menu', visible: :visible)

    find('.note-editor__bubble-menu button[title="Negrita"]').click

    expect(find('.note-editor__bubble-menu button[title="Negrita"]')['aria-pressed']).to eq('true')
    wait_for_stored_state { stored_first_marks == ['bold'] }
    expect(stored_first_marks).to eq(['bold'])
  end

  # --- helpers ---------------------------------------------------------------

  def set_timings
    page.execute_script(<<~JS)
      const group = document.querySelector('[data-controller="editor"]')
      group.setAttribute('data-editor-debounce-ms-value', '150')
      group.setAttribute('data-editor-max-wait-ms-value', '1000')
    JS
  end

  def editor
    find('.note-editor__document .ProseMirror')
  end

  def body
    note.reload.body
  end

  def stored_types
    body['content'].to_a.map { |node| node['type'] }
  end

  def stored_first_block
    body.dig('content', 0) || {}
  end

  def stored_paragraph_text
    stored_first_block.dig('content', 0, 'text')
  end

  def stored_first_marks
    # Marks live on the inline TEXT nodes; a partial selection splits the
    # text into several nodes, so collect the mark types from ALL of them.
    marks = []
    (stored_first_block['content'] || []).each do |node|
      (node['marks'] || []).each { |mark| marks << mark['type'] }
    end
    marks.uniq
  end

  def list_item_texts
    stored_first_block['content']&.map { |item| item.dig('content', 0, 'content', 0, 'text') }
  end

  def heading(text, level)
    { 'type' => 'heading', 'attrs' => { 'level' => level }, 'content' => [{ 'type' => 'text', 'text' => text }] }
  end

  def cell
    { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
      'content' => [{ 'type' => 'paragraph' }] }
  end

  def header_cell
    { 'type' => 'tableHeader', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
      'content' => [{ 'type' => 'paragraph' }] }
  end

  def table_body
    { 'type' => 'doc', 'content' => [
      { 'type' => 'table', 'content' => [
        { 'type' => 'tableRow', 'content' => [header_cell] },
        { 'type' => 'tableRow', 'content' => [cell] }
      ] },
      { 'type' => 'paragraph' }
    ] }
  end

  def select_backwards(editor, chars)
    chars.times { editor.send_keys(%i[shift arrow_left]) }
  end

  def toolbar_and_neighbors_geometry
    JSON.parse(page.evaluate_script(TOOLBAR_GEOMETRY_JS))
  end

  def hit_areas
    JSON.parse(page.evaluate_script(<<~JS))
      JSON.stringify(
        Array.from(document.querySelectorAll('.note-editor__toolbar button')).map((button) => {
          const rect = button.getBoundingClientRect()
          return { width: rect.width, height: rect.height }
        })
      )
    JS
  end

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

  def wait_until_toolbar(message, seconds: 8)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      raise "timed out waiting for #{message}" if deadline_passed?(deadline)
      return if yield

      sleep 0.05
    end
  end
end
