# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B10, spec S14 ("Lo mismo cuando este visualizando la tarea
# con su descripcion y demas"): the task dialogs close on a click on the
# backdrop, keeping unsaved edits in memory. Nothing is saved automatically.
RSpec.describe 'Task dialogs: close on outside click, keeping a draft (S14)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:task) { create(:task, column: todo, name: 'Revisar PR', description: 'Ver comentarios') }
  let(:dialog) { 'dialog.task-detail-dialog[open]' }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
    visit board_path(board)
  end

  def open_task(name = 'Revisar PR')
    find('.task-card__name', text: name).click
    expect(page).to have_selector(dialog)
  end

  def open_creation(name = '')
    find("#add-task-#{todo.id} .add-task__trigger").click
    find("#add-task-#{todo.id} .composer__field").send_keys(name)
    within("#add-task-#{todo.id}") { click_button 'Más opciones' }
    expect(page).to have_selector('#new_task_name:focus')
  end

  # A point on the backdrop: the viewport's corner, far from the dialog.
  def click_backdrop
    page.driver.browser.action.move_to_location(5, 5).click.perform
  end

  def close_outside
    click_backdrop
    expect(page).to have_no_selector('dialog[open]')
  end

  def edit(name: 'Nombre editado', description: 'Descripción editada', column: 'In Progress')
    within(dialog) do
      fill_in 'Nombre', with: name
      fill_in 'Descripción', with: description
      select column, from: 'Columna'
    end
  end

  def expect_fields(name:, description:, column:)
    within(dialog) do
      expect(page).to have_field('Nombre', with: name)
      expect(page).to have_field('Descripción', with: description)
      expect(page).to have_select('Columna', selected: column)
    end
  end

  def expect_draft_notice
    expect(page).to have_selector("#{dialog} .task-detail-dialog__draft", text: 'Cambios sin guardar')
  end

  def expect_no_draft_notice
    expect(page).to have_selector(dialog)
    expect(page).to have_no_selector('.task-detail-dialog__draft')
  end

  describe 'the task detail dialog' do
    it 'closes on a backdrop click without saving, and restores the edits with a notice' do
      open_task
      expect_no_draft_notice
      edit

      close_outside

      expect(task.reload).to have_attributes(name: 'Revisar PR', description: 'Ver comentarios', column_id: todo.id)

      open_task

      expect_fields(name: 'Nombre editado', description: 'Descripción editada', column: 'In Progress')
      expect_draft_notice
    end

    it 'keeps no draft when nothing was edited' do
      open_task
      close_outside

      open_task

      expect_no_draft_notice
    end

    it "keeps each task's draft to itself" do
      create(:task, column: todo, name: 'Otra', description: 'Suya')
      visit board_path(board)
      open_task
      edit
      close_outside

      open_task('Otra')

      expect_fields(name: 'Otra', description: 'Suya', column: 'To Do')
      expect_no_draft_notice
    end

    {
      'Cancelar' => -> { within(dialog) { click_button 'Cancelar' } },
      'the × button' => -> { find("#{dialog} button[aria-label='Cerrar']").click },
      'Esc' => -> { find("#{dialog} textarea").send_keys(:escape) }
    }.each do |label, close|
      it "discards the edits and the draft with #{label}" do
        open_task
        edit
        close_outside
        open_task
        expect_draft_notice

        instance_exec(&close)

        expect(page).to have_no_selector('dialog[open]')
        open_task
        expect_fields(name: 'Revisar PR', description: 'Ver comentarios', column: 'To Do')
        expect_no_draft_notice
      end
    end

    it 'clears the draft after a successful save' do
      open_task
      edit(column: 'To Do')
      close_outside
      open_task
      expect_draft_notice

      within(dialog) { click_button 'Guardar' }

      expect(page).to have_selector('.task-card__name', text: 'Nombre editado')
      expect(task.reload).to have_attributes(name: 'Nombre editado', description: 'Descripción editada')
      open_task('Nombre editado')
      expect_fields(name: 'Nombre editado', description: 'Descripción editada', column: 'To Do')
      expect_no_draft_notice
    end

    it 'keeps the edits of a failed save when closed from the backdrop' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      open_task
      edit
      within(dialog) { click_button 'Guardar' }
      expect(page).to have_selector('.task-detail-dialog__error', text: 'No se pudo guardar')

      close_outside
      open_task

      expect_fields(name: 'Nombre editado', description: 'Descripción editada', column: 'In Progress')
      expect_draft_notice
    end

    it 'keeps the newest edits, not an older draft, when a save fails' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      open_task
      edit
      close_outside
      open_task
      edit(name: 'Nombre final', description: 'Descripción final', column: 'Done')

      within(dialog) { click_button 'Guardar' }

      expect(page).to have_selector('.task-detail-dialog__error', text: 'No se pudo guardar')
      expect_fields(name: 'Nombre final', description: 'Descripción final', column: 'Done')
    end

    it 'stays open when a press that started inside ends on the backdrop' do
      open_task

      field = find("#{dialog} textarea")
      page.driver.browser.action.click_and_hold(field.native).move_to_location(5, 5).release.perform

      expect(page).to have_selector(dialog)
    end

    it 'stays open on a click on its own padding' do
      open_task

      box = page.evaluate_script("document.querySelector('dialog[open]').getBoundingClientRect().toJSON()")
      page.driver.browser.action.move_to_location(box['left'].to_i + 8, box['top'].to_i + 8).click.perform

      expect(page).to have_selector(dialog)
    end

    it 'leaves the delete confirmation dialog as it was' do
      open_task
      click_link 'Eliminar tarea'
      expect(page).to have_selector('dialog.delete-dialog[open]')

      click_backdrop

      expect(page).to have_selector('dialog.delete-dialog[open]')
      expect(page).to have_selector(dialog)
    end
  end

  describe 'the creation dialog' do
    it 'closes on a backdrop click creating nothing, and restores the edits for that column' do
      open_creation('Nueva')
      within(dialog) do
        fill_in 'Descripción', with: 'Con calma'
        select 'In Progress', from: 'Columna'
      end

      close_outside

      expect(Task.count).to eq(1)

      open_creation

      expect_fields(name: 'Nueva', description: 'Con calma', column: 'In Progress')
      expect_draft_notice
    end

    it 'keeps the name just typed in the composer and restores the rest' do
      open_creation('Primera idea')
      within(dialog) { fill_in 'Descripción', with: 'Con calma' }
      close_outside

      open_creation('Mejor nombre')

      expect_fields(name: 'Mejor nombre', description: 'Con calma', column: 'To Do')
      expect_draft_notice
    end

    it 'discards the draft with Cancelar' do
      open_creation('Nueva')
      close_outside
      open_creation
      within(dialog) { click_button 'Cancelar' }

      open_creation

      expect_fields(name: '', description: '', column: 'To Do')
      expect_no_draft_notice
    end

    it 'clears the draft after a successful save' do
      open_creation('Nueva')
      close_outside
      open_creation
      within(dialog) { click_button 'Guardar' }
      expect(page).to have_selector('.task-card__name', text: 'Nueva')

      open_creation

      expect_fields(name: '', description: '', column: 'To Do')
      expect_no_draft_notice
    end
  end
end
