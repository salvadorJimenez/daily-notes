# frozen_string_literal: true

require 'rails_helper'

# WU4 boards-crud (spec: boards-crud). Covers task 4.13 — Context Menu
# Renombrar/Eliminar on Board/Column/Task, contents-aware delete cascade
# copy at each level, and cancel leaving data untouched. Inline board/column
# CREATION (as opposed to rename) is already covered end-to-end by
# spec/system/board_view_spec.rb ("inline board creation", "append-only
# column creation") — not duplicated here. Real browser driver required:
# hover-revealed context-menu icons and inline text inputs are real DOM/JS
# interactions a `:rack_test` driver cannot exercise.
RSpec.describe 'Boards CRUD (context menu rename/delete, contents-aware cascade copy)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def open_context_menu(row)
    row.hover
    row.find('.context-menu__trigger').click
  end

  describe 'rename via context menu (spec: boards-crud "Rename via Context Menu")' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it 'renames a board from the sidebar row' do
      visit root_path

      row = find('.board', text: 'Sprint 12')
      open_context_menu(row)
      row.find('.context-menu__option', text: 'Renombrar').click

      field = row.find('.inline-form__input')
      field.set('Sprint 13')
      field.send_keys(:enter)

      expect(page).to have_selector('.note__link', text: 'Sprint 13')
    end

    it 'renames a column from its header' do
      visit board_path(board)

      # `.column` is the whole (tall) card — hovering its center would land
      # over the task list, not the header, and never trigger the header's
      # `:hover`-revealed context-menu icon. Hover/click on `.column__header`
      # specifically, but find the rename field (a sibling of the header,
      # not nested inside it) on the wider `.column` card.
      column = find('.column', text: 'To Do')
      header = column.find('.column__header')
      open_context_menu(header)
      header.find('.context-menu__option', text: 'Renombrar').click

      field = column.find('.inline-form__input')
      field.set('Backlog')
      field.send_keys(:enter)

      expect(page).to have_selector('.column__name', text: 'Backlog')
    end

    it 'renames a task card without opening the Task Detail modal' do
      to_do = board.columns.find_by(name: 'To Do')
      create(:task, column: to_do, name: 'Revisar PR')
      visit board_path(board)

      row = find('.task-card', text: 'Revisar PR')
      open_context_menu(row)
      row.find('.context-menu__option', text: 'Renombrar').click

      field = row.find('.inline-form__input')
      field.set('Revisar PR (v2)')
      field.send_keys(:enter)

      expect(page).to have_selector('.task-card__name', text: 'Revisar PR (v2)')
      expect(page).to have_no_selector('dialog[open].task-detail-dialog')
    end
  end

  describe 'delete confirmation copy (spec: boards-crud "Contents-aware delete confirmation copy")' do
    it 'shows the plain leaf-item copy for a task' do
      board = create(:board, user: user, name: 'Sprint 12')
      to_do = board.columns.find_by(name: 'To Do')
      create(:task, column: to_do, name: 'Revisar PR')
      visit board_path(board)

      row = find('.task-card', text: 'Revisar PR')
      open_context_menu(row)
      row.find('.context-menu__option', text: 'Eliminar').click

      expect(page).to have_selector('dialog.delete-dialog', text: 'Esta acción no se puede deshacer.')
    end

    it 'shows the plain leaf-item copy for an empty column (0 tasks)' do
      board = create(:board, user: user, name: 'Sprint 12')
      visit board_path(board)

      # See the "renames a column" test above: hover/click the header, not
      # the whole (tall) card.
      header = find('.column', text: 'Done').find('.column__header')
      open_context_menu(header)
      header.find('.context-menu__option', text: 'Eliminar').click

      expect(page).to have_selector('dialog.delete-dialog', text: 'Esta acción no se puede deshacer.')
    end

    it 'shows the cascade copy with the exact task count for a non-empty column' do
      board = create(:board, user: user, name: 'Sprint 12')
      to_do = board.columns.find_by(name: 'To Do')
      create_list(:task, 4, column: to_do)
      visit board_path(board)

      header = find('.column', text: 'To Do').find('.column__header')
      open_context_menu(header)
      header.find('.context-menu__option', text: 'Eliminar').click

      expect(page).to have_selector('dialog.delete-dialog',
                                    text: 'Esta acción también eliminará sus 4 tareas. No se puede deshacer.')
    end

    it 'shows the plain leaf-item copy for an empty board (0 columns)' do
      board = create(:board, user: user, name: 'Vacío')
      board.columns.destroy_all
      visit root_path

      row = find('.board', text: 'Vacío')
      open_context_menu(row)
      row.find('.context-menu__option', text: 'Eliminar').click

      expect(page).to have_selector('dialog.delete-dialog', text: 'Esta acción no se puede deshacer.')
    end

    it 'shows the cascade copy with the TOTAL task count summed across columns for a non-empty board' do
      board = create(:board, user: user, name: 'Sprint 12')
      to_do = board.columns.find_by(name: 'To Do')
      in_progress = board.columns.find_by(name: 'In Progress')
      create_list(:task, 3, column: to_do)
      create_list(:task, 2, column: in_progress)
      visit root_path

      row = find('.board', text: 'Sprint 12')
      open_context_menu(row)
      row.find('.context-menu__option', text: 'Eliminar').click

      expect(page).to have_selector('dialog.delete-dialog',
                                    text: 'Esta acción también eliminará sus 5 tareas. No se puede deshacer.')
    end
  end

  describe 'confirming/cancelling delete (spec: boards-crud cascade + "Cancelling leaves data untouched")' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it 'removes the board, its columns, and their tasks when confirmed' do
      to_do = board.columns.find_by(name: 'To Do')
      task = create(:task, column: to_do, name: 'Revisar PR')
      visit root_path

      row = find('.board', text: 'Sprint 12')
      open_context_menu(row)
      row.find('.context-menu__option', text: 'Eliminar').click
      click_button 'Eliminar'

      expect(page).to have_no_selector('.note__link', text: 'Sprint 12')
      expect(Board.exists?(board.id)).to be(false)
      expect(Task.exists?(task.id)).to be(false)
    end

    it 'leaves the column and its tasks untouched when the dialog is cancelled' do
      to_do = board.columns.find_by(name: 'To Do')
      task = create(:task, column: to_do, name: 'Revisar PR')
      visit board_path(board)

      header = find('.column', text: 'To Do').find('.column__header')
      open_context_menu(header)
      header.find('.context-menu__option', text: 'Eliminar').click
      expect(page).to have_selector('dialog[open].delete-dialog')

      find('.delete-dialog__cancel').click

      expect(page).to have_no_selector('dialog[open]')
      expect(Column.exists?(to_do.id)).to be(true)
      expect(Task.exists?(task.id)).to be(true)
    end

    # spec: boards-crud "Cancelling the dialog leaves data untouched" — the
    # canonical scenario in spec.md is written specifically about a Task
    # ("GIVEN the Delete Confirmation Dialog is open for a Task / WHEN the
    # user clicks Cancelar / THEN the Task is not deleted"); Board/Column
    # cancel behavior is covered above, this closes the Task-specific gap.
    it 'leaves the task untouched when the dialog is cancelled' do
      to_do = board.columns.find_by(name: 'To Do')
      task = create(:task, column: to_do, name: 'Revisar PR')
      visit board_path(board)

      row = find('.task-card', text: 'Revisar PR')
      open_context_menu(row)
      row.find('.context-menu__option', text: 'Eliminar').click
      expect(page).to have_selector('dialog[open].delete-dialog')

      find('.delete-dialog__cancel').click

      expect(page).to have_no_selector('dialog[open]')
      expect(Task.exists?(task.id)).to be(true)
    end
  end
end
