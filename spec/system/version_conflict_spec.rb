# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md T6: two windows on the same note or card. The one
# holding an older version is told, keeps its text and chooses; one window on its
# own is never told of a conflict (mcp-server specs S2, S3, S4 and S8).
RSpec.describe 'Version conflicts between two windows', type: :system do
  include NoteDraftHelpers
  include HeldRequestHelpers

  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let(:conflict_message) { 'Esta nota cambió en otro lugar. Tu texto sigue aquí y todavía no se ha guardado.' }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  def in_another_window(&)
    other = open_new_window
    within_window(other, &)
    other.close
  end

  describe 'a note' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto', body: document_of('base')) }
    let!(:other_note) { create(:note, folder: folder, title: 'Otra nota') }

    def written_elsewhere(text = ' de la otra')
      in_another_window do
        open_note
        type_at_end(text)
        wait_until('the other window save') { stored_text.end_with?(text) }
      end
    end

    def expect_conflict(text)
      expect(page).to have_css('.note-editor__conflict', text: conflict_message)
      expect(page).to have_button('Usar la versión nueva')
      expect(page).to have_button('Guardar la mía')
      expect(page).to have_css('.note-editor__document .ProseMirror[contenteditable="false"]', exact_text: text)
    end

    def expect_no_conflict
      expect(page).to have_no_css('.note-editor__conflict', visible: :visible)
      expect(page).to have_css('.note-editor__document .ProseMirror[contenteditable="true"]')
    end

    def expect_status_saved(text)
      wait_until("'#{text}' stored") { stored_text == text }
      expect_status('Guardado')
      expect_no_conflict
    end

    def stale_conflict
      open_note
      written_elsewhere
      type_at_end(' mía')
      expect_conflict('base mía')
    end

    it 'refuses the older window save and stops saving, keeping the text through a reload' do
      stale_conflict

      expect(stored_text).to eq('base de la otra')
      page.refresh

      expect_conflict('base mía')
      sleep 2 # longer than the debounce
      expect(stored_text).to eq('base de la otra')
    end

    it 'shows the newer text on "Usar la versión nueva", and goes on saving' do
      stale_conflict

      click_button 'Usar la versión nueva'

      expect_editor_text('base de la otra')
      expect_no_conflict
      type_at_end(' y sigo')
      expect_status_saved('base de la otra y sigo')
      page.refresh
      expect_editor_text('base de la otra y sigo')
    end

    it 'overwrites on "Guardar la mía", and goes on saving' do
      stale_conflict

      click_button 'Guardar la mía'

      expect_status_saved('base mía')
      type_at_end(' y sigo')
      expect_status_saved('base mía y sigo')
    end

    it 'asks again when the note changed again before "Guardar la mía"' do
      stale_conflict
      written_elsewhere(' otra vez')

      click_button 'Guardar la mía'

      expect_conflict('base mía')
      expect(stored_text).to eq('base de la otra otra vez')
      click_button 'Guardar la mía'
      expect_status_saved('base mía')
    end

    it 'tells of a save refused on leaving, and offers the choice on returning' do
      open_note
      written_elsewhere
      hold_debounce
      editor.send_keys(' mía')

      follow_note_link(other_note)

      expect(page).to have_css('.unsaved-notices',
                               text: 'No se guardó la nota «Plan de proyecto»: cambió en otro lugar.')
      expect(stored_text).to eq('base de la otra')
      follow_note_link(note)
      expect_conflict('base mía')
      expect(page).to have_no_css('.unsaved-notices')
    end

    it 'keeps the text of a save refused while reloading' do
      open_note
      written_elsewhere
      hold_debounce
      editor.send_keys(' mía')

      page.refresh

      expect_conflict('base mía')
      expect(stored_text).to eq('base de la otra')
    end

    it 'shows the last saved text on Back after another window wrote' do
      open_note
      follow_note_link(other_note)
      written_elsewhere

      page.go_back

      expect_editor_text('base de la otra')
      expect_no_conflict
      type_at_end(' y sigo')
      expect_status_saved('base de la otra y sigo')
    end

    describe 'one window on its own' do
      it 'saves while typing, renaming, leaving and coming back' do
        open_note
        type_at_end(' uno')
        expect_status_saved('base uno')

        find('h1.note-editor__title').click
        find('.note-editor__title-input').set('Plan nuevo')
        find('.note-editor__title-input').send_keys(:enter)
        wait_until('the title') { note.reload.title == 'Plan nuevo' }
        type_at_end(' dos')
        expect_status_saved('base uno dos')

        hold_debounce
        type_at_end(' tres')
        follow_note_link(other_note)
        page.go_back
        expect_editor_text('base uno dos tres')
        type_at_end(' cuatro')
        expect_status_saved('base uno dos tres cuatro')
      end

      it 'saves after a save whose answer was lost' do
        open_note
        control_network
        net('lose = true')
        type_at_end(' uno')
        expect_status('No se pudo guardar. Reintentando al seguir escribiendo.')

        type_at_end(' dos')

        expect_status_saved('base uno dos')
      end

      it 'saves what is typed after a reload, before the older save lands' do
        open_note
        hold_debounce
        type_at_end(' uno')

        with_slow_body_saves(2) do
          page.refresh
          expect_editor_text('base uno')
          type_at_end(' dos')
          wait_until('both stored') { stored_text == 'base uno dos' }
        end

        type_at_end(' tres')
        expect_status_saved('base uno dos tres')
      end
    end
  end

  describe 'a card' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }
    let!(:todo) { board.columns.find_by(name: 'To Do') }
    let!(:task) { create(:task, column: todo, name: 'Revisar PR', description: 'Ver comentarios') }
    let(:card_conflict) { 'La tarjeta cambió en otro lugar.' }

    before { visit board_path(board) }

    def changed_elsewhere(description: 'De la otra')
      in_another_window do
        visit board_path(board)
        open_task('Revisar PR')
        within(dialog) do
          fill_in 'Descripción', with: description
          click_button 'Guardar'
        end
        expect(page).to have_no_selector('dialog[open]')
      end
    end

    def save
      within(dialog) { click_button 'Guardar' }
    end

    def expect_card_conflict
      expect(page).to have_css('.task-detail-dialog__error', text: card_conflict)
      within(dialog) do
        expect(page).to have_field('Nombre', with: 'Mi nombre')
        expect(page).to have_field('Descripción', with: 'Ver comentarios')
      end
    end

    it 'shows the conflict with the typed values, and overwrites on saving again' do
      open_task('Revisar PR')
      within(dialog) { fill_in 'Nombre', with: 'Mi nombre' }
      changed_elsewhere

      save

      expect_card_conflict
      expect(task.reload).to have_attributes(name: 'Revisar PR', description: 'De la otra')
      save
      expect(page).to have_no_selector('dialog[open]')
      expect(task.reload).to have_attributes(name: 'Mi nombre', description: 'Ver comentarios')
    end

    it 'keeps the typed values of a refused dialog that is closed, and refuses them again' do
      open_task('Revisar PR')
      within(dialog) { fill_in 'Nombre', with: 'Mi nombre' }
      changed_elsewhere
      save
      expect_card_conflict
      close_outside

      open_task('Revisar PR')
      within(dialog) { expect(page).to have_field('Nombre', with: 'Mi nombre') }
      save

      expect(page).to have_css('.task-detail-dialog__error', text: card_conflict)
      expect(task.reload.name).to eq('Revisar PR')
    end

    it 'shows the conflict for a restored draft, keeping what was typed' do
      open_task('Revisar PR')
      within(dialog) { fill_in 'Descripción', with: 'Del borrador' }
      close_outside
      changed_elsewhere
      visit_board_again

      open_task('Revisar PR')
      within(dialog) { expect(page).to have_field('Descripción', with: 'Del borrador') }
      save

      expect(page).to have_css('.task-detail-dialog__error', text: card_conflict)
      expect(task.reload.description).to eq('De la otra')
      within(dialog) { expect(page).to have_field('Descripción', with: 'Del borrador') }
      save
      expect(page).to have_no_selector('dialog[open]')
      expect(task.reload.description).to eq('Del borrador')
    end

    # A Turbo visit: the draft lives in memory, so no full reload.
    def visit_board_again
      find('.sidebar a', text: 'Sprint 12').click
      expect(page).to have_css('.board-view__title', text: 'Sprint 12')
    end

    it 'saves a draft after renaming the card here, without a conflict' do
      open_task('Revisar PR')
      within(dialog) { fill_in 'Descripción', with: 'Del borrador' }
      close_outside
      open_rename("#task_#{task.id}")
      find("#task_#{task.id} .inline-form__input").set('Nuevo nombre')
      find("#task_#{task.id} .inline-form__input").send_keys(:enter)
      expect(page).to have_css("#task_#{task.id} .task-card__name", exact_text: 'Nuevo nombre')

      open_task('Nuevo nombre')
      save

      expect(page).to have_no_selector('dialog[open]')
      expect(task.reload).to have_attributes(name: 'Nuevo nombre', description: 'Del borrador')
    end
  end
end
