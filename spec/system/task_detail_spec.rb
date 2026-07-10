# frozen_string_literal: true

require 'rails_helper'

# WU3 task-detail (spec: task-detail). Real browser driver required: opening
# the Task Detail modal, editing via explicit Save, and the "Eliminar tarea"
# <dialog> Delete Confirmation are all real DOM/JS interactions a
# `:rack_test` driver cannot exercise.
RSpec.describe 'Task Detail modal (open, explicit Save, Column move, delete)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:column) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:task) { create(:task, column: column, name: 'Revisar PR', description: 'Ver comentarios') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  describe 'opening a task shows its current values (spec: "Task Detail modal opens pre-filled")' do
    it 'opens the modal pre-filled with name, description, and the current column selected' do
      visit board_path(board)

      find('.task-card__name', text: 'Revisar PR').click

      expect(page).to have_selector('dialog.task-detail-dialog[open]')
      expect(page).to have_field('task[name]', with: 'Revisar PR')
      expect(page).to have_field('task[description]', with: 'Ver comentarios')
      expect(page).to have_select('task[column_id]', selected: 'To Do')
    end
  end

  describe 'explicit Save persists edits, no autosave-on-blur' do
    it 'does NOT persist a field edit until Guardar is clicked' do
      visit board_path(board)
      find('.task-card__name', text: 'Revisar PR').click

      fill_in 'task[description]', with: 'Cambié la descripción'
      find_field('task[description]').send_keys(:tab) # blur the edited field, unlike Blocks' autosave

      expect(task.reload.description).to eq('Ver comentarios')
    end

    it 'persists name/description edits once Guardar is clicked' do
      visit board_path(board)
      find('.task-card__name', text: 'Revisar PR').click

      fill_in 'task[name]', with: 'Revisar PR (listo)'
      fill_in 'task[description]', with: 'Aprobado'
      click_button 'Guardar'

      expect(page).to have_selector('.task-card__name', text: 'Revisar PR (listo)')
      expect(task.reload.name).to eq('Revisar PR (listo)')
      expect(task.reload.description).to eq('Aprobado')
      expect(page).to have_no_selector('dialog[open]')
    end
  end

  describe 'changing the Column select and saving moves the task' do
    it 'moves the task into the newly selected column' do
      visit board_path(board)
      find('.task-card__name', text: 'Revisar PR').click

      select 'In Progress', from: 'task[column_id]'
      click_button 'Guardar'

      in_progress_column = find('.column', text: 'In Progress')
      expect(in_progress_column).to have_selector('.task-card__name', text: 'Revisar PR')

      to_do_column = find('.column', text: 'To Do')
      expect(to_do_column).to have_no_selector('.task-card__name', text: 'Revisar PR')

      expect(task.reload.column_id).to eq(in_progress.id)
    end
  end

  describe '"Eliminar tarea" deletes and closes the modal' do
    it 'destroys the task and closes the dialog' do
      visit board_path(board)
      find('.task-card__name', text: 'Revisar PR').click

      click_link 'Eliminar tarea'
      expect(page).to have_selector('dialog.delete-dialog', text: 'Esta acción no se puede deshacer.')

      click_button 'Eliminar'

      expect(page).to have_no_selector('.task-card__name', text: 'Revisar PR')
      expect(page).to have_no_selector('dialog[open]')
      expect(Task.exists?(task.id)).to be(false)
    end
  end

  # CRITICAL fix regression coverage: this is the level that actually
  # catches the original bug — a request spec alone can assert the response
  # status, but only a real browser session proves Turbo's own
  # `event.detail.success` semantics (driven by the actual fetch/redirect
  # behavior) end-to-end, i.e. that the dialog stays open and the visible
  # error banner appears instead of the edit being silently discarded.
  describe 'a DB-level write failure on Save shows a visible error and keeps the dialog open' do
    it 'stays open with the error banner shown, and does not discard the edit' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')

      visit board_path(board)
      find('.task-card__name', text: 'Revisar PR').click

      fill_in 'task[name]', with: 'Revisar PR (listo)'
      click_button 'Guardar'

      expect(page).to have_selector('dialog.task-detail-dialog[open]')
      expect(page).to have_selector('.task-detail-dialog__error', text: 'No se pudo guardar')
      expect(task.reload.name).to eq('Revisar PR')
    end
  end
end
