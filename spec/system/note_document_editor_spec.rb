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

  describe 'save on leaving the note (continuous-editor T2a)' do
    # RED observed before the fix: disconnect cleared the debounce timer, so
    # the last edit inside the 500 ms window was silently dropped.
    it 'flushes a pending save when navigating to another note within the debounce window' do
      create(:note, folder: folder, title: 'Otra nota')
      visit note_path(note)

      editor = find('.note-editor__document .ProseMirror')
      editor.click
      install_fetch_tracker
      fetches_before = page.evaluate_script('window.__fetchTracker.started')
      editor.send_keys('Texto urgente')

      # Leaving within the 500 ms debounce window: the pending save must be
      # flushed on disconnect, not dropped.
      find('.note__link', text: 'Otra nota').click
      wait_for_fetch_settle(fetches_before)

      find('.note__link', text: note.title).click
      expect(page).to have_selector('.note-editor__document', text: 'Texto urgente')
    end
  end

  describe 'visible save status (continuous-editor T2a)' do
    # RED observed before the fix: saves failed silently (no status element
    # at all) and a failure was never retried by a later edit.
    it 'shows the error status after a failed save and clears it after a later successful save' do
      visit note_path(note)
      editor = find('.note-editor__document .ProseMirror')
      editor.click
      stub_patch_to_fail_once
      editor.send_keys('Texto con error')

      expect(page).to have_selector('.note-editor__save-status--error',
                                    text: 'No se pudo guardar. Reintentando al seguir escribiendo.')

      restore_patch
      editor.send_keys(' y corregido')

      expect(page).to have_selector('.note-editor__save-status', text: 'Guardado')
    end
  end

  describe 'Tiptap loads only where it is used (continuous-editor T2a)' do
    # RED observed before the fix: controllers are eager-loaded on every
    # page, and the controller's static imports pulled the tiptap/
    # prosemirror modules into board pages too.
    it 'requests no tiptap/prosemirror module on a board page but does on a note page' do
      board = create(:board, user: user, name: 'Tablero general')

      visit board_path(board)
      board_resources = page.evaluate_script("performance.getEntriesByType('resource').map((entry) => entry.name)")

      expect(board_resources.grep(/tiptap|prosemirror/i)).to be_empty

      visit note_path(note)
      note_resources = page.evaluate_script("performance.getEntriesByType('resource').map((entry) => entry.name)")

      expect(note_resources.grep(/tiptap|prosemirror/i)).not_to be_empty
    end
  end

  # Stubs window.fetch so the NEXT note PATCH answers 500 (a non-2xx save
  # failure) and later calls go through untouched.
  def stub_patch_to_fail_once # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
    page.execute_script(<<~JS)
      window.__originalFetch = window.__originalFetch || window.fetch;
      window.__patchFailureArmed = true;
      window.fetch = function (...args) {
        const options = args[1] || {};
        if (window.__patchFailureArmed && options.method === 'PATCH') {
          window.__patchFailureArmed = false;
          return Promise.resolve(new Response(null, { status: 500 }));
        }
        return window.__originalFetch.apply(this, args);
      };
    JS
  end # rubocop:enable Metrics/MethodLength

  def restore_patch
    page.execute_script('window.fetch = window.__originalFetch')
  end
end
