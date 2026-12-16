# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T3 (S4, S6): the typed shortcuts for the bullet list,
# the checklist and the code block, the checkbox toggle, and the floating
# bar's limits inside those nodes. Real browser driver
# (selenium_chrome_headless): typing, Enter and the checkbox click are
# contenteditable interactions a :rack_test driver cannot exercise. Every
# example asserts the STORED `Note#body` — the debounced autosave is
# awaited with the shared fetch-settle helpers (no fixed sleeps) — and the
# parity example drives a whole document through and asserts the server
# stores it, which is what proves browser and server cannot drift.
RSpec.describe 'Note editor lists and code block (continuous-editor T3)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  it 'typing "- " starts a bullet list and Enter adds a second item' do
    editor = start_editor

    editor.send_keys('- Uno')
    editor.send_keys(:enter)
    editor.send_keys('Dos')

    wait_for_stored_state { bullet_items == %w[Uno Dos] }
    expect(bullet_items).to eq(%w[Uno Dos])
  end

  it 'Enter on an empty item leaves the list' do
    editor = start_editor

    editor.send_keys('- Uno')
    editor.send_keys(:enter)
    editor.send_keys(:enter)

    wait_for_stored_state { stored_types == %w[bulletList paragraph] }
    expect(stored_types).to eq(%w[bulletList paragraph])
  end

  it 'typing "1. " starts a numbered list, Enter adds a second item (V5/S5)' do
    editor = start_editor

    editor.send_keys('1. Uno')
    editor.send_keys(:enter)
    editor.send_keys('Dos')

    wait_for_stored_state { ordered_items == %w[Uno Dos] }
    expect(ordered_items).to eq(%w[Uno Dos])
    # The exact attrs Tiptap's OrderedList serializes (measured in the
    # browser): start always present, type nil — the shape the server
    # validator accepts (spec/models/notes/document_spec.rb).
    expect(body.dig('content', 0, 'attrs')).to eq('start' => 1, 'type' => nil)
  end

  it 'a non-default typed number is stored in start (typing "5. ")' do
    editor = start_editor

    editor.send_keys('5. Cinco')

    wait_for_stored_state { body.dig('content', 0, 'type') == 'orderedList' }
    expect(body.dig('content', 0, 'attrs')).to eq('start' => 5, 'type' => nil)
  end

  it 'Enter on an empty numbered item leaves the list' do
    editor = start_editor

    editor.send_keys('1. Uno')
    editor.send_keys(:enter)
    editor.send_keys(:enter)

    wait_for_stored_state { stored_types == %w[orderedList paragraph] }
    expect(stored_types).to eq(%w[orderedList paragraph])
  end

  # Tiptap's own default shortcut (Mod-Shift-7); BOTH variants are sent
  # (same pattern as the formatting spec): on any platform exactly one
  # fires, so one pair = exactly one toggle.
  it 'Mod-Shift-7 toggles a numbered list (V5/S5)' do
    editor = start_editor

    editor.send_keys('Uno')
    select_backwards(editor, 3)
    editor.send_keys([:control, :shift, '7'])
    editor.send_keys([:meta, :shift, '7'])

    wait_for_stored_state { stored_types == %w[orderedList] }
    expect(stored_types).to eq(%w[orderedList])
  end

  it 'typing "[ ] " starts a checklist and clicking the checkbox stores checked: true, surviving a reload' do
    editor = start_editor

    editor.send_keys('[ ] Comprar pan')
    wait_for_stored_state { stored_task_checked?(false) }
    expect(stored_task_checked?(false)).to be(true)

    find('ul[data-type="taskList"] input[type="checkbox"]').click
    wait_for_stored_state { stored_task_checked?(true) }
    expect(stored_task_checked?(true)).to be(true)

    visit note_path(note)
    expect(page).to have_selector('ul[data-type="taskList"] li[data-checked="true"] input[type="checkbox"]')
  end

  it 'three backticks create a code block whose text is stored verbatim' do
    editor = start_editor

    editor.send_keys('```', :space, 'def correr', :enter, '  hola', :enter, 'fin')

    wait_for_stored_state { code_stored?("def correr\n  hola\nfin") }
    expect(code_stored?("def correr\n  hola\nfin")).to be(true)
  end

  it 'offers no formatting in a code block' do
    editor = start_editor

    editor.send_keys('```', :space, 'codigo')
    select_backwards(editor, 6)

    expect(page).to have_no_selector('.note-editor__bubble-menu', visible: :visible)
  end

  it 'disables the heading buttons inside a list item (no button silently does nothing)' do
    editor = start_editor

    editor.send_keys('- Uno dos')
    select_backwards(editor, 7)

    expect(page).to have_selector('.note-editor__bubble-menu', visible: :visible)
    expect(find('button[title="Título 1"]')[:disabled]).to eq('true')
    expect(find('button[title="Negrita"]')[:disabled]).to eq('false')
  end

  # PARITY guard: one sequence driven entirely through the real
  # keyboard/inputs (list, checklist, code block, back to paragraph,
  # headings, marks) whose saved document is ACCEPTED and stored — if the
  # browser schema and the server allowlist ever drift, this fails. The
  # headings go through the floating bar (the Mod-Alt chords are
  # platform-dependent — on macOS the Ctrl variant types a literal digit,
  # which would pollute the stored document).
  it 'drives a full document through the keyboard and the server stores it exactly' do
    editor = start_editor

    editor.send_keys('intro', :enter)
    editor.send_keys('- punto', :enter, 'dos', :enter, :enter)
    editor.send_keys('Título')
    select_backwards(editor, 6)
    find('button[title="Título 1"]').click
    editor.send_keys(:arrow_right)
    editor.send_keys(:enter)
    editor.send_keys('[ ] tarea')
    find('ul[data-type="taskList"] input[type="checkbox"]').click
    editor.send_keys(:enter, :enter)
    editor.send_keys('```', :space, 'x = 1', :enter, '  y = 2', :arrow_down)
    editor.send_keys('fuera')
    select_backwards(editor, 5)
    find('button[title="Negrita"]').click

    wait_for_stored_state { parity_document_stored? }
    expect(parity_document_stored?).to be(true)
  end

  # --- helpers ---------------------------------------------------------------

  def start_editor
    visit note_path(note)
    editor = find('.note-editor__document .ProseMirror')
    editor.click
    install_fetch_tracker
    editor
  end

  # Several updates can queue SEPARATE saves (e.g. the checkbox toggle and
  # the click's focus transaction), so waiting for one settled fetch is not
  # enough — this loops (only on real fetches, no fixed sleeps) until the
  # STORED document satisfies the block. The deadline is checked BETWEEN
  # Selenium calls and a timeout RAISES with a clear message.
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

  def select_backwards(editor, chars)
    chars.times { editor.send_keys(%i[shift arrow_left]) }
  end

  def body
    note.reload.body
  end

  def stored_types
    body['content'].to_a.map { |node| node['type'] }
  end

  def bullet_items
    body.dig('content', 0, 'content')&.map { |item| item.dig('content', 0, 'content', 0, 'text') }
  end

  def ordered_items
    body.dig('content', 0, 'content')&.map { |item| item.dig('content', 0, 'content', 0, 'text') }
  end

  def stored_task_checked?(checked)
    stored_types == %w[taskList] && body.dig('content', 0, 'content', 0, 'attrs', 'checked') == checked
  end

  def code_stored?(text)
    stored_types == %w[codeBlock] && body.dig('content', 0, 'content', 0, 'text') == text
  end

  def parity_document_stored?
    content = body['content']
    return false unless content.map { |node| node['type'] } ==
                        %w[paragraph bulletList heading taskList codeBlock paragraph]

    parity_outside_stored?(content) && parity_bullets_stored?(content) && parity_heading_stored?(content) &&
      parity_task_stored?(content) && parity_code_stored?(content)
  end

  def parity_outside_stored?(content)
    outside = content.dig(5, 'content', 0) || {}
    outside['text'] == 'fuera' && (outside['marks'] || []).any? { |mark| mark['type'] == 'bold' }
  end

  def parity_bullets_stored?(content)
    content.dig(1, 'content')&.map { |item| item.dig('content', 0, 'content', 0, 'text') } == %w[punto dos]
  end

  def parity_heading_stored?(content)
    content.dig(2, 'attrs', 'level') == 1 && content.dig(2, 'content', 0, 'text') == 'Título'
  end

  def parity_task_stored?(content)
    content.dig(3, 'content', 0, 'attrs', 'checked') == true &&
      content.dig(3, 'content', 0, 'content', 0, 'content', 0, 'text') == 'tarea'
  end

  def parity_code_stored?(content)
    content.dig(4, 'content', 0, 'text') == "x = 1\n  y = 2"
  end
end
