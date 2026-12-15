# frozen_string_literal: true

require 'rails_helper'

# WU5 folder/note CRUD (spec: notes-crud, note-editor "Note title is
# directly editable inline" [task 5.11]). Real browser driver required:
# clicking the NOTAS "+" affordance, opening/typing into an inline text
# input, opening the row Context Menu popover, and driving the native
# <dialog> Delete Confirmation are all real DOM/JS interactions a
# `:rack_test` driver cannot exercise.
RSpec.describe 'Notes CRUD (inline create/rename, delete confirmation)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def blur(field)
    field.send_keys(:tab)
  end

  describe 'inline folder creation (spec: notes-crud "Inline folder creation")' do
    it 'creates a folder with a typed name' do
      visit root_path

      # Scoped to NOTAS: boards-core WU2 added a second `.sidebar-section__add`
      # button for TABLEROS, so an unscoped selector is now ambiguous.
      find('.sidebar-section.notas .sidebar-section__add').click
      field = find('.folder--inline-form .inline-form__input')
      field.set('Trabajo')
      field.send_keys(:enter)

      expect(page).to have_selector('.folder__name', text: 'Trabajo')
    end

    it 'falls back to "Sin título" when submitted with an empty name' do
      visit root_path

      # Scoped to NOTAS: boards-core WU2 added a second `.sidebar-section__add`
      # button for TABLEROS, so an unscoped selector is now ambiguous.
      find('.sidebar-section.notas .sidebar-section__add').click
      find('.folder--inline-form .inline-form__input').send_keys(:enter)

      expect(page).to have_selector('.folder__name', text: 'Sin título')
    end
  end

  describe 'inline note creation (spec: notes-crud "Inline note creation inside a folder")' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }

    it 'creates a blank note and opens it directly in the editor, no inline input step' do
      visit root_path

      # `.folder__actions` (add-note + context-menu icons) is only revealed
      # on hover (design-brief §5 Screen 10 "Folder row — hover") — a real
      # `hover` is needed before Capybara/Selenium treats it as visible.
      row = find('.folder', text: 'Trabajo')
      row.hover
      row.find('.folder__add-note').click

      expect(page).to have_selector('.note-editor__title', text: 'Sin título')

      # S17 (notes-sidebar-improvements): creation redirects to the new note, so
      # the URL points at it and the sidebar renders its folder open with the new
      # row marked as the open one (no manual expand needed).
      expect(page).to have_current_path(%r{\A/notes/\d+\z})
      expect(page).to have_selector('.folder:not(.collapsed) .note__link--current', text: 'Sin título')
    end
  end

  describe 'rename via context menu (spec: notes-crud "Rename via Context Menu")' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Sin título') }

    it 'renames a folder' do
      visit root_path

      row = find('.folder', text: 'Trabajo')
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Renombrar').click

      field = row.find('.inline-form__input')
      field.set('Proyectos')
      field.send_keys(:enter)

      expect(page).to have_selector('.folder__name', text: 'Proyectos')
    end

    it 'renames a note' do
      visit root_path
      find('.folder__header', text: 'Trabajo').click # expand

      row = find('.note', text: 'Sin título')
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Renombrar').click

      field = row.find('.inline-form__input')
      field.set('Plan Q3')
      field.send_keys(:enter)

      expect(page).to have_selector('.note__link', text: 'Plan Q3')
    end
  end

  describe 'delete confirmation copy (spec: notes-crud "Contents-aware delete confirmation copy")' do
    it 'shows the plain leaf-item copy for a note' do
      folder = create(:folder, user: user, name: 'Trabajo')
      create(:note, folder: folder, title: 'Plan Q3')
      visit root_path
      find('.folder__header', text: 'Trabajo').click

      row = find('.note', text: 'Plan Q3')
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Eliminar').click

      expect(page).to have_selector('dialog.delete-dialog', text: 'Esta acción no se puede deshacer.')
    end

    it 'shows the plain leaf-item copy for an empty folder' do
      create(:folder, user: user, name: 'Vacía')
      visit root_path

      row = find('.folder', text: 'Vacía')
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Eliminar').click

      expect(page).to have_selector('dialog.delete-dialog', text: 'Esta acción no se puede deshacer.')
    end

    it 'shows the cascade copy with the exact note count for a non-empty folder' do
      folder = create(:folder, user: user, name: 'Trabajo')
      create_list(:note, 3, folder: folder)
      visit root_path

      row = find('.folder', text: 'Trabajo')
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Eliminar').click

      expect(page).to have_selector('dialog.delete-dialog',
                                    text: 'Esta acción también eliminará sus 3 notas. No se puede deshacer.')
    end
  end

  # spec: notes-crud "Confirmed delete cascades correctly", "Cancelling the dialog leaves data untouched"
  describe 'confirming/cancelling delete' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note1) { create(:note, folder: folder, title: 'Nota uno') }
    let!(:note2) { create(:note, folder: folder, title: 'Nota dos') }

    it 'removes the folder, its notes, and their blocks when confirmed' do
      create(:block, :paragraph, note: note1)
      visit root_path

      row = find('.folder', text: 'Trabajo')
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Eliminar').click
      click_button 'Eliminar'

      expect(page).to have_no_selector('.folder__name', text: 'Trabajo')
      expect(Folder.exists?(folder.id)).to be(false)
      expect(Note.exists?(note1.id)).to be(false)
      expect(Note.exists?(note2.id)).to be(false)
    end

    it 'leaves the note untouched when the dialog is cancelled' do
      visit root_path
      find('.folder__header', text: 'Trabajo').click

      row = find('.note', text: 'Nota uno')
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Eliminar').click
      expect(page).to have_selector('dialog[open].delete-dialog')

      find('.delete-dialog__cancel').click

      expect(page).to have_no_selector('dialog[open]')
      expect(Note.exists?(note1.id)).to be(true)
    end
  end

  # visual-improvements V1 (S1): deleting the note that is open in the main
  # panel must not leave its editor painted on screen.
  describe 'deleting the note that is open (visual-improvements V1)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:open_note) { create(:note, folder: folder, title: 'Nota abierta') }
    let!(:other_note) { create(:note, folder: folder, title: 'Nota ajena') }

    def delete_from_sidebar(title)
      row = find('.note', text: title)
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Eliminar').click
      click_button 'Eliminar'
    end

    it 'replaces the open note with the empty state and resets the address' do
      visit note_path(open_note)
      expect(page).to have_selector('.note-editor__title-wrap', text: 'Nota abierta')

      delete_from_sidebar('Nota abierta')

      expect(page).to have_selector('.main-panel__empty', text: 'Selecciona una nota o un tablero')
      expect(page).to have_no_selector('.note-editor')
      expect(page).to have_no_selector('.note-editor__document')
      expect(page).to have_current_path(root_path)
      expect(Note.exists?(open_note.id)).to be(false)
    end

    it 'leaves the open note on screen when ANOTHER note is deleted' do
      visit note_path(open_note)
      expect(page).to have_selector('.note-editor__title-wrap', text: 'Nota abierta')

      delete_from_sidebar('Nota ajena')

      expect(page).to have_no_selector('.note', text: 'Nota ajena')
      expect(page).to have_selector('.note-editor__title-wrap', text: 'Nota abierta')
      expect(page).to have_no_selector('.main-panel__empty')
      expect(page).to have_current_path(note_path(open_note))
    end
  end

  # CRITICAL: a failed DELETE otherwise left the confirm button silently
  # re-enabled with no feedback (dialog_controller.js#handleSubmitEnd).
  describe 'delete confirmation error feedback (dialog resilience)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan Q3') }

    it 'shows an inline error message instead of silently re-enabling the button' do
      visit root_path
      find('.folder__header', text: 'Trabajo').click

      row = find('.note', text: 'Plan Q3')
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Eliminar').click
      expect(page).to have_selector('dialog[open].delete-dialog')

      # A true network-level failure (dropped connection, DNS failure) isn't
      # reproducible deterministically over Selenium without flakiness;
      # dispatching the exact Turbo event the controller listens for
      # exercises the real Stimulus wiring end-to-end regardless of network
      # conditions.
      page.execute_script(<<~JS)
        document.querySelector('dialog.delete-dialog')
          .dispatchEvent(new CustomEvent('turbo:submit-end', { bubbles: true, detail: { success: false } }))
      JS

      expect(page).to have_selector('.delete-dialog__error', text: 'No se pudo eliminar. Inténtalo de nuevo.')
      expect(Note.exists?(note.id)).to be(true)
    end
  end

  describe 'note title inline-edit (task 5.11, spec: note-editor "Note title is directly editable inline")' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Sin título') }

    it 'edits the title inline via click-to-edit, autosaving on blur' do
      visit note_path(note)

      find('.note-editor__title').click
      field = find('.note-editor__title-input')
      field.set('Plan de proyecto')
      blur(field)

      expect(page).to have_selector('.note-editor__title', text: 'Plan de proyecto')
      expect(note.reload.title).to eq('Plan de proyecto')
    end

    # WARNING: the title field reuses the same `autosave` Stimulus
    # controller as the old per-block edit forms did, but that reuse was
    # never directly tested on the title field itself.
    it 'does not submit or persist a change when the title field is blurred unmodified' do
      visit note_path(note)

      find('.note-editor__title').click
      field = find('.note-editor__title-input')
      blur(field)

      # No edit was made before blur, so autosave must not submit at all:
      # the field stays in edit mode (no turbo_stream swap happened, since
      # nothing was submitted) and the stored title is untouched (spec:
      # "Unmodified blur does not create a spurious save conflict").
      expect(page).to have_selector('.note-editor__title-input')
      expect(note.reload.title).to eq('Sin título')
    end

    it 'does not submit or persist a blank title when cleared and blurred' do
      visit note_path(note)

      find('.note-editor__title').click
      field = find('.note-editor__title-input')
      field.set('')
      blur(field)

      # Give the 300ms debounce window a chance to fire before asserting
      # nothing happened — a bare `have_selector` check can otherwise
      # false-pass by observing the field before the timer runs.
      sleep 0.5

      # Blank content is skipped, same as an unmodified blur (design.md
      # decision #5, PR4) — the field stays in edit mode and the stored
      # title is untouched.
      expect(page).to have_selector('.note-editor__title-input')
      expect(note.reload.title).to eq('Sin título')
    end
  end
end
