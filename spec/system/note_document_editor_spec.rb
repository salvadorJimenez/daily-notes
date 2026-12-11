# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T1 (S7): the note page mounts ONE continuous Tiptap
# rich-text document ABOVE the old block list (S8 keeps the blocks working
# until T5), autosaving the document as JSON via a debounced PATCH to
# /notes/:id. Real browser driver required: typing into a contenteditable
# ProseMirror document and the debounced window.fetch save are real
# DOM/JS interactions a :rack_test driver cannot exercise. The debounced
# PATCH is awaited via the shared fetch-settle helper (same pattern the
# block/column/task reorder specs use for sortable_controller.js's async
# fetch) — no fixed sleep guessing at the debounce window.
RSpec.describe 'Note document editor (continuous-editor T1)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  it 'types into the continuous document, autosaves, and shows the text after a reload' do
    create(:block, :paragraph, note: note, content: { 'text' => 'Bloque viejo' })
    visit note_path(note)

    editor = find('.note-editor__document .ProseMirror')
    editor.click
    install_fetch_tracker
    fetches_before = page.evaluate_script('window.__fetchTracker.started')
    editor.send_keys('Hola mundo')

    wait_for_fetch_settle(fetches_before)

    visit note_path(note)

    expect(page).to have_selector('.note-editor__document', text: 'Hola mundo')
    # S8: the old blocks coexist untouched below the editor.
    expect(page).to have_selector('.block--paragraph', text: 'Bloque viejo')
  end

  # Undo is a basic editing expectation (S1: "cosas basicas como de word o confluence").
  # Ctrl and Cmd are both sent so the example does not depend on the browser platform.
  it 'undoes typing with the keyboard shortcut' do
    visit note_path(note)
    editor = find('.note-editor__document .ProseMirror')
    editor.click
    editor.send_keys('Texto equivocado')
    expect(editor).to have_text('Texto equivocado')

    editor.send_keys([:control, 'z'])
    editor.send_keys([:meta, 'z'])

    expect(editor).to have_no_text('Texto equivocado')
  end
end
