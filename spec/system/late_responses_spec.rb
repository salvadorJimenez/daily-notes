# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md, E1-E5: a response that arrives late never
# replaces or closes what is being typed. Real browser: what a Turbo Stream or
# frame response does to the page only exists in a rendered one.
RSpec.describe 'Late responses leave what is being typed', type: :system do
  include NoteDraftHelpers
  include HeldRequestHelpers

  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan') }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:task) { create(:task, column: todo, name: 'Revisar PR') }
  let!(:other) { create(:task, column: todo, name: 'Otra') }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
    visit board_path(board)
  end

  def type_in_other_task
    open_task('Otra')
    within(dialog) { fill_in 'Descripción', with: 'Escribiendo' }
  end

  def expect_other_task_untouched
    expect(page).to have_selector(dialog, count: 1)
    within(dialog) { expect_fields('Nombre' => 'Otra', 'Descripción' => 'Escribiendo') }
    expect(page).to have_no_content('Content missing')
  end

  def expect_fields(values)
    values.each { |label, value| expect(page).to have_field(label, with: value) }
  end

  def save_and_close(name)
    open_task('Revisar PR')
    within(dialog) do
      fill_in 'Nombre', with: name
      click_button 'Guardar'
    end
    wait_for_held
    close_dialog
  end

  describe 'a dialog save answered after another dialog was opened (E1)' do
    it 'closes only the dialog that was saved' do
      hold_requests('^/tasks/')
      save_and_close('Renombrada')
      type_in_other_task

      release_requests

      expect(page).to have_css('.task-card__name', text: 'Renombrada')
      sleep 0.3
      expect_other_task_untouched
    end

    it 'leaves it alone when the creation dialog is answered' do
      hold_requests('^/columns/')
      open_creation(todo, 'Nueva')
      within(dialog) { click_button 'Guardar' }
      wait_for_held
      close_dialog
      type_in_other_task

      release_requests

      expect(page).to have_css('.task-card__name', text: 'Nueva')
      sleep 0.3
      expect_other_task_untouched
    end

    it 'leaves it alone when a task is deleted' do
      hold_requests('^/tasks/')
      open_task('Revisar PR')
      within(dialog) { click_link 'Eliminar tarea' }
      within('dialog.delete-dialog[open]') do
        click_button 'Eliminar'
        click_button 'Cancelar'
      end
      wait_for_held
      close_dialog
      type_in_other_task

      release_requests

      expect(page).to have_no_css('.task-card__name', text: 'Revisar PR')
      sleep 0.3
      expect_other_task_untouched
    end

    it 'leaves it alone when the save failed in the database' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      hold_requests('^/tasks/')
      save_and_close('Renombrada')
      type_in_other_task

      release_requests
      sleep 0.8

      expect_other_task_untouched
    end

    it 'leaves it alone when the task was deleted elsewhere' do
      hold_requests('^/tasks/')
      save_and_close('Renombrada')
      type_in_other_task
      task.destroy!

      release_requests
      sleep 0.8

      expect_other_task_untouched
    end

    it 'forgets the draft of a creation saved after its dialog was closed' do
      hold_requests('^/columns/')
      open_creation(todo, 'Nueva')
      within(dialog) do
        fill_in 'Descripción', with: 'Con calma'
        click_button 'Guardar'
      end
      wait_for_held
      close_outside

      release_requests
      expect(page).to have_css('.task-card__name', text: 'Nueva')
      open_creation(todo)

      within(dialog) { expect(page).to have_field('Descripción', with: '') }
      expect(page).to have_no_css('.task-detail-dialog__draft')
    end

    it 'keeps what was sent when the save fails after the dialog was cancelled' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      hold_requests('^/tasks/')
      save_and_close('Renombrada')
      type_in_other_task
      release_requests
      sleep 0.8
      close_dialog

      open_task('Revisar PR')

      within(dialog) { expect(page).to have_field('Nombre', with: 'Renombrada') }
      expect(page).to have_css('.task-detail-dialog__draft', text: 'Cambios sin guardar')
    end
  end

  describe 'a failed save that no dialog on screen shows (R4-001)' do
    let(:notice) do
      'No se guardó la tarea «Revisar PR». Los cambios que escribiste se conservan al volver a abrirla.'
    end

    def expect_notice(inside = 'html')
      expect(page).to have_css("#{inside} .unsaved-notices[role='alert'] p", text: notice)
    end

    def fail_in_database
      allow_any_instance_of(Task).to receive(:save!).and_raise(ActiveRecord::StatementInvalid, 'stub')
    end

    { 'fails in the database' => -> { fail_in_database },
      'is redirected to sign in' => -> { page.driver.browser.manage.delete_all_cookies } }.each do |label, break_save|
      it "says so in the dialog opened since, without taking the focus, when it #{label}" do
        hold_requests('^/tasks/')
        save_and_close('Renombrada')
        type_in_other_task
        instance_exec(&break_save)

        release_requests

        expect_notice(dialog)
        expect_other_task_untouched
        expect(page.evaluate_script('document.activeElement.name')).to eq('task[description]')
        close_dialog
        expect_notice
        click_button 'Entendido'
        expect(page).to have_no_css('.unsaved-notices')
      end
    end

    it 'says so while something else is being typed, until the task is opened again' do
      hold_requests('^/tasks/')
      save_and_close('Renombrada')
      open_card_composer(todo).send_keys('A medias')
      fail_in_database

      release_requests

      expect_notice
      expect(page).to have_css("#add-task-#{todo.id} .composer__field:focus")
      open_task('Revisar PR')
      expect(page).to have_no_css('.unsaved-notices')
    end

    describe 'with a label still being applied' do
      let!(:urgent) { create(:label, board: board, name: 'Urgente') }
      let!(:study) { create(:label, board: board, name: 'Estudio') }

      before { visit board_path(board) }

      def save_with_label(name)
        hold_requests('/labels/')
        open_task('Revisar PR')
        click_button 'Editar etiquetas'
        find("#label-editor-#{urgent.id} [data-label-name]").set(name)
        within(dialog) do
          fill_in 'Nombre', with: 'Renombrada'
          click_button 'Guardar'
        end
        wait_for_held
        close_dialog
      end

      it 'still saves the task when its dialog was closed' do
        save_with_label('Hoy')

        release_requests

        wait_until('the task') { task.reload.name == 'Renombrada' }
        expect(page).to have_no_css('.unsaved-notices')
      end

      it 'says so when the dialog was replaced meanwhile' do
        save_with_label('Hoy')
        type_in_other_task

        release_requests

        expect_notice(dialog)
        expect(task.reload.name).to eq('Revisar PR')
      end

      it 'says so when the label cannot be applied after closing' do
        save_with_label('Estudio')

        release_requests

        expect_notice
        expect(task.reload.name).to eq('Revisar PR')
      end
    end
  end

  describe 'the column composer (E2)' do
    def field = find('#add-column-affordance .composer__field')

    it 'keeps the next name typed while a column is being created' do
      hold_requests('^/boards/')
      find('#add-column-affordance .column__add-trigger').click
      field.send_keys('Revisión', :enter)
      wait_for_held
      field.send_keys('Pruebas')

      release_requests

      expect(page).to have_css('.column__name', text: 'Revisión')
      sleep 0.3
      expect(field.value).to eq('Pruebas')
      expect(page).to have_css('#add-column-affordance .composer__field:focus')

      field.send_keys(:enter)
      expect(page).to have_css('.column__name', text: 'Pruebas')
    end
  end

  describe 'a rename with something half-typed inside (E3)' do
    let(:composer) { "#add-task-#{todo.id} .composer__field" }

    def rename(row, name)
      open_rename(row)
      field = find("#{row} > [data-inline-edit-target='form'] .inline-form__input")
      field.set(name)
      field.send_keys(:enter)
    end

    it 'keeps the card composer and the card rename of a renamed column' do
      open_card_composer(todo).send_keys('A medias')
      open_rename("#task_#{other.id}")
      find("#task_#{other.id} .inline-form__input").set('Otra a medias')

      rename("#column_#{todo.id}", 'Done')

      expect(page).to have_css("#column_#{todo.id} .column__name", text: 'Done')
      expect(page).to have_css("#column_#{todo.id}[data-column-rule='success']")
      expect(page).to have_css("#column_#{todo.id} .task-card[data-muted='true']", count: 2)
      expect(page).to have_css("#column-#{todo.id}-tasks[data-muted-column='true']")
      expect(page).to have_no_css("#column_#{todo.id} > .column__inline-form")
      expect(find("#task_#{other.id} .inline-form__input").value).to eq('Otra a medias')
      expect(open_card_composer(todo).value).to eq('A medias')
      expect(todo.reload.name).to eq('Done')
    end

    it 'keeps the note rename of a renamed folder, which stays open' do
      find("#folder_#{folder.id} .folder__header").click
      open_rename("#note_#{note.id}")
      find("#note_#{note.id} .inline-form__input").set('Plan a medias')

      rename("#folder_#{folder.id}", 'Casa')

      expect(page).to have_css("#folder_#{folder.id} .folder__name", text: 'Casa')
      expect(page).to have_no_css("#folder_#{folder.id} > .folder__inline-form")
      expect(page).to have_no_css("#folder_#{folder.id}.collapsed")
      expect(page).to have_css("#folder_#{folder.id} .folder__header [data-collapse-target='chevronDown']")
      expect(page).to have_no_css("#folder_#{folder.id} .folder__header [data-collapse-target='chevronRight']")
      expect(find("#note_#{note.id} .inline-form__input").value).to eq('Plan a medias')
    end
  end

  describe 'a late response while a title or card name is being typed (E4)' do
    let(:title_field) { '.note-editor__title-input' }

    def rename_from_sidebar_and_type_title
      visit note_path(note)
      hold_requests('^/notes/')
      open_rename("#note_#{note.id}")
      field = find("#note_#{note.id} .inline-form__input")
      field.set('Desde la barra')
      field.send_keys(:enter)
      wait_for_held
      find('h1.note-editor__title').click
    end

    it 'keeps the title being typed, and saves it over the earlier rename' do
      rename_from_sidebar_and_type_title
      find(title_field).set('Título propio')

      release_requests

      expect(page).to have_css("#note-link-#{note.id}", exact_text: 'Desde la barra')
      sleep 0.3
      expect(find(title_field).value).to eq('Título propio')
      expect(page).to have_css("#{title_field}:focus")

      find(title_field).send_keys(:enter)

      expect(page).to have_css('h1.note-editor__title', exact_text: 'Título propio')
      wait_until('the title') { note.reload.title == 'Título propio' }
      expect(page).to have_no_css('.note-editor__title-status')
    end

    it 'shows the new name in a title field opened but not typed in' do
      rename_from_sidebar_and_type_title

      release_requests

      expect(page).to have_css("#{title_field}:focus")
      wait_until('the new name') { find(title_field).value == 'Desde la barra' }
      find(title_field).send_keys(:enter)
      expect(page).to have_css('h1.note-editor__title', exact_text: 'Desde la barra')
      expect(note.reload.title).to eq('Desde la barra')
    end

    it 'does not send a title that failed earlier over the newer rename' do
      visit note_path(note)
      control_network
      net('failSaves = 500')
      find('h1.note-editor__title').click
      find(title_field).set('No guardado')
      find(title_field).send_keys(:enter)
      expect(page).to have_css('.note-editor__title-status')
      # Leaving the field for the sidebar sends it again, and it fails again.
      open_rename("#note_#{note.id}")
      sleep 0.6
      net('failSaves = 0')
      hold_requests('^/notes/')
      field = find("#note_#{note.id} .inline-form__input")
      field.set('Desde la barra')
      field.send_keys(:enter)
      wait_for_held
      # The failed title field is still open: focusing it again types nothing.
      page.execute_script("document.querySelector('.note-editor__title-input').focus()")

      release_requests

      wait_until('the new name') { find(title_field).value == 'Desde la barra' }
      # Unsaved titles are sent again when the browser is back online.
      page.execute_script("window.dispatchEvent(new Event('online'))")
      sleep 0.8
      expect(note.reload.title).to eq('Desde la barra')
      expect(page).to have_css("#note-link-#{note.id}", exact_text: 'Desde la barra')
    end

    it 'replaces the editor of a deleted note even with its title focused' do
      visit note_path(note)
      hold_requests('^/notes/')
      find("#note_#{note.id} .note__row").hover
      find("#note_#{note.id} .context-menu__trigger").click
      find("#note_#{note.id} .context-menu__option", text: 'Eliminar').click
      within('dialog.delete-dialog[open]') do
        click_button 'Eliminar'
        click_button 'Cancelar'
      end
      wait_for_held
      find('h1.note-editor__title').click

      release_requests

      expect(page).to have_no_css('.note-editor__title-input', visible: :all)
    end

    def save_from_dialog(column)
      open_task('Revisar PR')
      within(dialog) do
        fill_in 'Nombre', with: 'Desde el diálogo'
        select column, from: 'Columna' if column
        click_button 'Guardar'
      end
    end

    def save_dialog_and_rename_card(column: nil)
      hold_requests('^/tasks/')
      save_from_dialog(column)
      wait_for_held
      close_dialog
      open_rename("#task_#{task.id}")
      find("#task_#{task.id} .inline-form__input").set('Nombre propio')
    end

    it 'keeps the card name being typed, and saves it' do
      save_dialog_and_rename_card

      release_requests

      expect(page).to have_no_css('dialog.task-detail-dialog', visible: :all)
      sleep 0.3
      field = find("#task_#{task.id} .inline-form__input")
      expect(field.value).to eq('Nombre propio')
      field.send_keys(' final', :enter)

      expect(page).to have_css("#task_#{task.id} .task-card__name", exact_text: 'Nombre propio final')
      expect(task.reload.name).to eq('Nombre propio final')
    end

    it 'shows a moved card in its new column once renamed' do
      in_progress = board.columns.find_by(name: 'In Progress')
      save_dialog_and_rename_card(column: 'In Progress')

      release_requests

      expect(page).to have_no_css('dialog.task-detail-dialog', visible: :all)
      sleep 0.3
      field = find("#task_#{task.id} .inline-form__input")
      expect(field.value).to eq('Nombre propio')
      field.send_keys(:enter)

      expect(page).to have_css("#column-#{in_progress.id}-tasks .task-card__name", exact_text: 'Nombre propio')
      expect(page).to have_css("#task_#{task.id}", count: 1)
    end

    it 'shows the late change once a failed rename is discarded with Esc' do
      save_dialog_and_rename_card
      release_requests
      expect(page).to have_no_css('dialog.task-detail-dialog', visible: :all)
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      field = find("#task_#{task.id} .inline-form__input")
      field.send_keys(:enter)
      expect(page).to have_css("#task_#{task.id} .inline-form__error")

      field.send_keys(:escape)

      expect(page).to have_css("#task_#{task.id} .task-card__name", exact_text: 'Desde el diálogo')
    end
  end

  describe 'typing after Guardar (E5)' do
    let(:fields) { ['Nombre', 'Descripción', 'Columna', 'Fecha límite'] }

    it 'disables the fields while saving, but not closing' do
      hold_requests('^/tasks/')
      open_task('Revisar PR')
      within(dialog) do
        fill_in 'Nombre', with: 'Renombrada'
        click_button 'Guardar'
      end
      wait_for_held

      within(dialog) do
        fields.each { |label| expect(page).to have_field(label, disabled: true) }
        expect(page).to have_button('Cancelar', disabled: false)
      end

      release_requests
      expect(page).to have_no_selector('dialog[open]')
      expect(task.reload.name).to eq('Renombrada')
    end

    it 'enables them again after a failed save' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      open_task('Revisar PR')
      within(dialog) do
        click_button 'Guardar'
        expect(page).to have_css('.task-detail-dialog__error', text: 'No se pudo guardar')
        fields.each { |label| expect(page).to have_field(label, disabled: false) }
        expect(page).to have_button('Guardar', disabled: false)
        expect(page).to have_no_css('.unsaved-notices')
      end
    end

    it 'enables them again when the request never leaves' do
      open_task('Revisar PR')
      page.execute_script("window.fetch = () => Promise.reject(new TypeError('Failed to fetch'))")

      within(dialog) do
        fill_in 'Nombre', with: 'Sin red'
        click_button 'Guardar'
        expect(page).to have_css('.task-detail-dialog__error', text: 'Sin conexión')
        fields.each { |label| expect(page).to have_field(label, disabled: false) }
      end
    end
  end
end
