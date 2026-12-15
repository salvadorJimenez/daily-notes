# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T2b (S1, S2, S3): the floating formatting bar over the
# text selection, the keyboard shortcuts, the placeholder + empty-document
# height, and the title that must not look like an input. Same reasoning as
# note_document_editor_spec.rb: a :rack_test driver cannot exercise
# contenteditable selection/marks or computed styles, so these are real
# selenium_chrome_headless specs. The debounced PATCH is awaited via the
# shared fetch-settle helpers (no fixed sleeps) and every formatting
# command is asserted on the STORED `Note#body` JSON, not just the DOM.
RSpec.describe 'Note editor formatting (continuous-editor T2b)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  describe 'floating formatting bar (S3)' do
    it 'appears over a non-empty text selection and is hidden without one' do
      visit note_path(note)
      editor = type_text('Hola mundo')

      # No selection yet: the bar must not be visible.
      expect(page).to have_no_selector('.note-editor__bubble-menu', visible: :visible)

      select_backwards(editor, 4)

      expect(page).to have_selector('.note-editor__bubble-menu', visible: :visible)
    end

    it 'applies Negrita from the bar, marks the button active, and stores the bold mark' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 4)
      expect(page).to have_selector('.note-editor__bubble-menu', visible: :visible)

      find('.note-editor__bubble-menu button[title="Negrita"]').click

      # The button reflects the active state of the mark it toggles.
      expect(find('.note-editor__bubble-menu button[title="Negrita"]')['aria-pressed']).to eq('true')
      expect_stored_mark('bold', present: true)
    end

    it 'applies Cursiva from the bar and stores the italic mark' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 4)
      expect(page).to have_selector('.note-editor__bubble-menu', visible: :visible)

      find('.note-editor__bubble-menu button[title="Cursiva"]').click

      expect_stored_mark('italic', present: true)
    end

    it 'applies Tachado from the bar and stores the strike mark' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 4)
      expect(page).to have_selector('.note-editor__bubble-menu', visible: :visible)

      find('.note-editor__bubble-menu button[title="Tachado"]').click

      expect_stored_mark('strike', present: true)
    end

    it 'applies Título 2 from the bar and stores a level-2 heading' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 4)
      expect(page).to have_selector('.note-editor__bubble-menu', visible: :visible)

      find('.note-editor__bubble-menu button[title="Título 2"]').click

      expect_stored_heading(2)
    end

    it 'applies Texto normal from the bar and stores a paragraph again' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 4)
      find('.note-editor__bubble-menu button[title="Título 2"]').click
      select_backwards(editor, 4)
      expect(page).to have_selector('.note-editor__bubble-menu', visible: :visible)

      find('.note-editor__bubble-menu button[title="Texto normal"]').click

      expect_stored_paragraph
    end
  end

  describe 'keyboard shortcuts (S3)' do
    # Tiptap's `Mod-` prefix resolves to Cmd on macOS and Ctrl elsewhere, so
    # BOTH variants are sent for every command (same pattern as the undo
    # spec): on any given platform exactly one of the two fires, so one pair
    # = exactly one application — platform-independent, and a broken binding
    # never changes the stored document either way.
    it 'toggles bold with Ctrl-b and Cmd-b' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 10)

      editor.send_keys([:control, 'b'])
      editor.send_keys([:meta, 'b'])
      expect_stored_mark('bold', present: true)

      select_backwards(editor, 10)
      editor.send_keys([:control, 'b'])
      editor.send_keys([:meta, 'b'])
      expect_stored_mark('bold', present: false)
    end

    it 'toggles italic with Ctrl-i and Cmd-i' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 10)

      editor.send_keys([:control, 'i'])
      editor.send_keys([:meta, 'i'])
      expect_stored_mark('italic', present: true)

      select_backwards(editor, 10)
      editor.send_keys([:control, 'i'])
      editor.send_keys([:meta, 'i'])
      expect_stored_mark('italic', present: false)
    end

    it 'toggles strike with Ctrl-Shift-s and Cmd-Shift-s' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 10)

      editor.send_keys([:control, :shift, 's'])
      editor.send_keys([:meta, :shift, 's'])
      expect_stored_mark('strike', present: true)

      select_backwards(editor, 10)
      editor.send_keys([:control, :shift, 's'])
      editor.send_keys([:meta, :shift, 's'])
      expect_stored_mark('strike', present: false)
    end

    it 'turns the paragraph into headings with Ctrl-Alt-1/2/3 and Cmd-Alt variants' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 10)

      editor.send_keys([:control, :alt, '1'])
      editor.send_keys([:meta, :alt, '1'])
      expect_stored_heading(1)

      editor.send_keys([:control, :alt, '2'])
      editor.send_keys([:meta, :alt, '2'])
      expect_stored_heading(2)

      editor.send_keys([:control, :alt, '3'])
      editor.send_keys([:meta, :alt, '3'])
      expect_stored_heading(3)
    end

    it 'returns to normal text with Ctrl-Alt-0 and Cmd-Alt-0' do
      visit note_path(note)
      editor = type_text('Hola mundo')
      select_backwards(editor, 10)

      editor.send_keys([:control, :alt, '1'])
      editor.send_keys([:meta, :alt, '1'])
      expect_stored_heading(1)

      editor.send_keys([:control, :alt, '0'])
      editor.send_keys([:meta, :alt, '0'])
      expect_stored_paragraph
    end
  end

  # Pins the browser schema to the server allowlist: if a later slice enables a
  # node or mark in the editor without extending Notes::Document (or the other
  # way round), the two can no longer drift apart silently.
  describe 'editor schema (S3)' do
    it 'exposes exactly the node and mark types the server allowlist accepts' do
      visit note_path(note)
      find('.note-editor__document .ProseMirror')

      schema_keys = lambda do |kind|
        page.evaluate_script(
          "Object.keys(document.querySelector('.ProseMirror').editor.schema.#{kind}).sort()"
        )
      end

      expect(schema_keys.call('nodes')).to eq(Notes::Document::ALLOWED_NODE_TYPES.sort)
      expect(schema_keys.call('marks')).to eq(Notes::Document::ALLOWED_MARK_TYPES.sort)
    end
  end

  describe 'placeholder and empty height (S1)' do
    it 'shows the Spanish placeholder in the empty document and hides it after typing' do
      visit note_path(note)
      # The editor mounts after the dynamic tiptap imports resolve.
      expect(page).to have_selector('.note-editor__document .ProseMirror')
      expect(placeholder_content).to eq('"Escribe aquí, usa / para insertar o selecciona texto para darle formato"')

      find('.note-editor__document .ProseMirror').send_keys('Hola')

      expect(page).to have_no_selector('.ProseMirror .is-editor-empty')
    end

    it 'gives the empty document a compact ~6rem area that grows with content' do
      visit note_path(note)

      min_height = page.evaluate_script(
        "getComputedStyle(document.querySelector('.note-editor__document')).minHeight"
      )
      expect(min_height).to eq('96px')
    end
  end

  describe 'title without input look (S2)' do
    # T4b (owner: "Title look. I want no underline"): asserted WHILE the
    # field is focused, on computed style and geometry — the caret is the
    # accepted focus cue, and no border on any side, no outline, no shadow
    # and no background tint may show in any state. The field must also be
    # the SAME HEIGHT as the h1 (the old 1px focus underline made it jump).
    it 'renders the editing field with plain heading typography and no chrome while focused' do
      visit note_path(note)
      # The h1 is hidden while the field is edited, so its height is
      # measured BEFORE the click (the field must match it while focused).
      heading_height = page.evaluate_script(
        "document.querySelector('.note-editor__title').getBoundingClientRect().height"
      )
      find('.note-editor__title').click
      find('.note-editor__title-input')
      # The inline-edit controller focuses the field on activation — the
      # assertions below are the FOCUSED state.
      expect(page.evaluate_script('document.activeElement.className')).to eq('note-editor__title-input')

      heading = computed_style('.note-editor__title', %w[fontSize fontWeight])
      style = computed_style('.note-editor__title-input',
                             %w[fontSize fontWeight borderTopWidth borderRightWidth
                                borderLeftWidth borderBottomWidth backgroundColor boxShadow
                                outlineStyle outlineWidth])
      input_height = page.evaluate_script(
        "document.querySelector('.note-editor__title-input').getBoundingClientRect().height"
      )

      expect(style['fontSize']).to eq(heading['fontSize'])
      expect(style['fontWeight']).to eq(heading['fontWeight'])
      expect(style['borderTopWidth']).to eq('0px')
      expect(style['borderRightWidth']).to eq('0px')
      expect(style['borderLeftWidth']).to eq('0px')
      expect(style['borderBottomWidth']).to eq('0px')
      expect(style['backgroundColor']).to eq('rgba(0, 0, 0, 0)')
      expect(style['boxShadow']).to eq('none')
      expect(style['outlineStyle'] == 'none' || style['outlineWidth'] == '0px').to be(true)
      expect(input_height).to eq(heading_height)
    end
  end

  # --- helpers ---------------------------------------------------------------

  def type_text(text)
    editor = find('.note-editor__document .ProseMirror')
    editor.click
    editor.send_keys(text)
    editor
  end

  def select_backwards(editor, chars)
    chars.times { editor.send_keys(%i[shift arrow_left]) }
  end

  # The document only reaches the server through the debounced autosave.
  # Several updates can queue SEPARATE saves (a selection change already
  # schedules one before the command's toggle), so waiting for one settled
  # fetch is not enough — this loops (still only on real fetches, no fixed
  # sleeps) until the STORED document satisfies the block. The deadline is
  # checked BETWEEN Selenium calls (never with Timeout.timeout, which would
  # interrupt an in-flight driver request and corrupt the session) and a
  # timeout RAISES instead of falling through vacuously.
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

  def expect_stored_mark(type, present:)
    # Marks live on the TEXT node inside the block, not on the block itself:
    # doc > paragraph > text(marks: [bold]).
    wait_for_stored_state { marks_include?(type) == present }
    expect(marks_include?(type)).to be(present)
  end

  def marks_include?(type)
    # Marks live on the inline TEXT nodes inside the block; selecting only
    # part of the text splits it into several text nodes, so check them all.
    inline_nodes = note.reload.body.dig('content', 0, 'content') || []
    inline_nodes.any? { |node| (node['marks'] || []).any? { |mark| mark['type'] == type } }
  end

  def expect_stored_heading(level)
    wait_for_stored_state { heading_at_level?(level) }
    expect(heading_at_level?(level)).to be(true)
  end

  def heading_at_level?(level)
    body = note.reload.body
    body.dig('content', 0, 'type') == 'heading' && body.dig('content', 0, 'attrs', 'level') == level
  end

  def expect_stored_paragraph
    wait_for_stored_state { note.reload.body.dig('content', 0, 'type') == 'paragraph' }
    expect(note.reload.body.dig('content', 0, 'type')).to eq('paragraph')
  end

  def placeholder_content
    page.evaluate_script(
      "getComputedStyle(document.querySelector('.ProseMirror p.is-editor-empty'), '::before').content"
    )
  end

  def computed_style(selector, properties)
    # `evaluate_script` evaluates an EXPRESSION (not a function body), so the
    # multi-step read is wrapped in an IIFE; the returned string is JSON.
    json = page.evaluate_script(
      "(function() { const s = getComputedStyle(document.querySelector('#{selector}')); " \
      "return JSON.stringify(Object.fromEntries(#{properties.inspect}.map((p) => [p, s[p]]))); })()"
    )
    JSON.parse(json)
  end
end
