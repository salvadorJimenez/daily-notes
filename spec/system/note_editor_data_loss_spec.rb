# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md, A1 and A2: the note's text is never lost or
# overwritten by stale content in the same browser, and a newer save made
# elsewhere still wins. Real browser: the leave flush, the Turbo renders, the
# snapshot cache and the browser storage only exist in a rendered page.
RSpec.describe 'Note text kept across leaving, reloading and failed saves', type: :system do
  include NoteDraftHelpers

  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let!(:other_note) { create(:note, folder: folder, title: 'Otra nota') }
  let(:failed_status) { 'No se pudo guardar. Reintentando al seguir escribiendo.' }
  let(:recovered_status) { 'Cambios sin guardar recuperados y guardados.' }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  # Types without letting the debounce save, so only leaving can.
  def type_unsaved(text)
    hold_debounce
    editor.send_keys(text)
    expect(stored_text).not_to include(text)
  end

  def expect_kept_and_appendable(text = 'hola')
    expect_editor_text(text)
    type_at_end(' mundo')
    wait_until("'#{text} mundo' stored") { stored_text == "#{text} mundo" }
  end

  describe 'leaving before the save has landed (A1)' do
    it 'keeps the text after clicking the open note own link' do
      open_note
      type_unsaved('hola')
      mark_editor

      click_link note.title, id: "note-link-#{note.id}"

      expect_new_editor
      expect_kept_and_appendable
    end

    it 'keeps the text after changing the sort order' do
      open_note
      type_unsaved('hola')
      mark_editor

      find('.sidebar-section.notas .sidebar-section__sort .context-menu__trigger').click
      find('.sidebar-section.notas .context-menu__option', text: 'Nombre (A-Z)').click

      expect_new_editor
      expect_kept_and_appendable
    end

    it 'keeps the text after a reload that is answered before the save lands' do
      open_note
      type_unsaved('hola')
      mark_editor

      with_slow_body_saves(2) do
        page.refresh

        expect_new_editor
        expect_editor_text('hola')
        wait_until('the text stored') { stored_text == 'hola' }
      end

      expect_kept_and_appendable
    end

    it 'keeps the text when leaving and returning while the save is still on its way' do
      open_note
      control_network
      net("hold('save')")
      type_unsaved('hola')
      follow_note_link(other_note)

      follow_note_link(note)

      expect_editor_text('hola')
      net("release('save')")
      wait_until('the text stored') { stored_text == 'hola' }
      expect_kept_and_appendable
    end

    it 'keeps the text when a page rendered before the save arrives after it' do
      open_note
      control_network
      net("hold('save')")
      net("pagePath = '#{note_path(note)}'")
      net("hold('page')")
      type_unsaved('hola')
      follow_note_link(other_note)
      click_link note.title, id: "note-link-#{note.id}"
      sleep 0.5 # the server has rendered the page, without the text

      net("release('save')")
      wait_until('the text stored') { stored_text == 'hola' }
      sleep 0.5 # the save's answer reaches the browser before the page's
      net("release('page')")

      expect(page).to have_css('h1.note-editor__title', text: note.title)
      expect_kept_and_appendable
    end

    it 'shows no cached preview that could be typed into over a newer version' do
      note.update!(body: document_of('hola'))
      open_note
      control_network
      follow_note_link(other_note)
      note.update!(body: document_of('hola nuevo'))
      net("pagePath = '#{note_path(note)}'")
      net("hold('page')")

      click_link note.title, id: "note-link-#{note.id}"
      sleep 0.5 # time for a preview to be rendered

      expect(page).to have_no_css("#editor_note_#{note.id}", wait: 0)
      net("release('page')")
      expect_editor_text('hola nuevo')
      expect(stored_text).to eq('hola nuevo')
    end
  end

  describe 'a save that fails on leaving (A2)' do
    # Types, leaves and lets the flush answer 500.
    def leave_with_failed_save(text)
      open_note
      control_network
      net('failSaves = 500')
      type_unsaved(text)
      follow_note_link(other_note)
    end

    it 'shows the text and the failure after Back, and saves it once the server answers' do
      leave_with_failed_save('hola')

      page.go_back

      expect_editor_text('hola')
      expect(page).to have_css('.note-editor__save-status--error', exact_text: failed_status)
      net('failSaves = 0')
      page.execute_script("window.dispatchEvent(new Event('online'))")
      wait_until('the text stored') { stored_text == 'hola' }
    end

    it 'shows Guardado, not a stuck Guardando, on a page restored after a save' do
      open_note
      type_unsaved('hola')
      follow_note_link(other_note)
      wait_until('the flush on leave') { stored_text == 'hola' }

      page.go_back

      expect_editor_text('hola')
      expect(page).to have_no_css('.note-editor__save-status', text: 'Guardando…')
    end

    it 'recovers and saves the text after a reload' do
      leave_with_failed_save('hola')

      visit note_path(note)

      expect_editor_text('hola')
      expect_status(recovered_status)
      expect(stored_text).to eq('hola')
    end

    # Chrome's offline emulation lets the keepalive flush through, so the
    # network failure is made in the page.
    it 'recovers the text after leaving while offline' do
      open_note
      control_network
      net('offline = true')
      type_unsaved('hola')
      follow_note_link(other_note)
      expect(stored_text).to eq('')

      visit note_path(note)

      expect_editor_text('hola')
      expect_status(recovered_status)
      expect(stored_text).to eq('hola')
    end

    it 'keeps the local text when a save whose answer was lost is followed by many failures' do
      open_note
      control_network
      page.execute_script("document.querySelector('.note-editor').dataset.editorDebounceMsValue = '50'")
      net('lose = true')
      editor.send_keys('a')
      expect_status(failed_status)
      net('failSaves = 500')
      'bcdefg'.each_char.with_index(2) do |character, saves|
        editor.send_keys(character)
        wait_until("save #{saves}") { page.evaluate_script('window.__net.saves') >= saves }
      end
      visit note_path(note)
      expect_editor_text('abcdefg')
    end

    it 'keeps the recovered text marked unsaved while it still cannot be saved' do
      leave_with_failed_save('hola')

      follow_note_link(note)

      expect_editor_text('hola')
      expect(page).to have_css('.note-editor__save-status--error', exact_text: failed_status)
      expect(stored_text).to eq('')
    end
  end

  describe 'a newer version saved elsewhere' do
    def leave_with_unsaved_draft
      open_note
      control_network
      net('failSaves = 500')
      type_unsaved('hola')
      follow_note_link(other_note)
    end

    def expect_server_version_kept(text)
      expect_editor_text(text)
      sleep 1 # a restored copy would have been sent by now
      expect(stored_text).to eq(text)
    end

    it 'is not overwritten by an unsaved local copy, which is kept to choose' do
      leave_with_unsaved_draft
      note.update!(body: document_of('desde otro equipo'))

      visit note_path(note)

      expect(page).to have_css('.note-editor__conflict', text: 'Esta nota cambió en otro lugar.')
      expect_editor_text('hola')
      sleep 1 # the local copy would have been sent by now
      expect(stored_text).to eq('desde otro equipo')

      click_button 'Usar la versión nueva'

      expect_server_version_kept('desde otro equipo')
    end

    it 'wins when it goes back to what the note held before the local save' do
      note.update!(body: document_of('antes'))
      open_note
      type_at_end(' y después')
      expect_status('Guardado')
      wait_until('the edit stored') { stored_text == 'antes y después' }
      note.update!(body: document_of('antes'))

      visit note_path(note)

      expect_server_version_kept('antes')
    end

    it 'does not drop an unsaved local copy when only the title changed' do
      leave_with_unsaved_draft
      note.update!(title: 'Otro título')

      visit note_path(note)

      expect_editor_text('hola')
      wait_until('the text stored') { stored_text == 'hola' }
    end
  end

  describe 'browser storage that cannot be used' do
    def expect_editor_to_work
      follow_note_link(other_note)
      follow_note_link(note)
      editor.click
      type_unsaved('hola')
      mark_editor
      click_link note.title, id: "note-link-#{note.id}"
      expect_new_editor
      expect_kept_and_appendable
    end

    it 'keeps working, from memory, when the storage quota is exhausted' do
      visit note_path(note)
      page.execute_script(<<~JS)
        Storage.prototype.setItem = () => { throw new DOMException('full', 'QuotaExceededError') }
      JS

      expect_editor_to_work
    end

    it 'keeps working, from memory, when storage is disabled' do
      visit note_path(note)
      page.execute_script(<<~JS)
        for (const name of ['sessionStorage', 'localStorage']) {
          Object.defineProperty(window, name, {
            configurable: true,
            get() { throw new DOMException('denied', 'SecurityError') }
          })
        }
      JS

      expect_editor_to_work
    end
  end
end
