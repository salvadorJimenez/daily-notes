# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B12: a column's count and cards follow a delete or a move from
# the edit dialog without a reload, in both views, and no rename input on the
# board page shares an id with a dialog field.
RSpec.describe 'Board View column counts and unique ids (B12)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task_a) { create(:task, column: todo, name: 'A') }
  let!(:task_b) { create(:task, column: todo, name: 'B') }
  let(:dialog) { 'dialog.task-detail-dialog[open]' }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  def card_selector(task) = ".task-card[data-id='#{task.id}']"

  def open_task(task)
    find("#{card_selector(task)} .task-card__name").click
    expect(page).to have_selector(dialog)
  end

  def move_from_dialog(task, to:)
    open_task(task)
    within(dialog) do
      select to.name, from: 'Columna'
      click_button 'Guardar'
    end
    expect(page).to have_no_selector('dialog[open]')
  end

  def delete_from_dialog(task)
    open_task(task)
    within(dialog) { click_link 'Eliminar tarea' }
    within('dialog.delete-dialog[open]') { click_button 'Eliminar' }
    expect(page).to have_no_selector('dialog[open]')
  end

  def delete_from_card(task)
    card = find(card_selector(task))
    card.hover
    card.find('.context-menu__trigger').click
    card.find('.context-menu__option', text: 'Eliminar').click
    within('dialog.delete-dialog[open]') { click_button 'Eliminar' }
    expect(page).to have_no_selector('dialog[open]')
  end

  def expect_counts(todo_count, in_progress_count, done_count)
    { todo => todo_count, in_progress => in_progress_count, done => done_count }.each do |column, count|
      expect(page).to have_selector("#column-#{column.id}-count", exact_text: count.to_s)
    end
  end

  def expect_card_in(task, column, muted:)
    expect(page).to have_selector("#column-#{column.id}-tasks > #{card_selector(task)}[data-muted='#{muted}']")
    expect(page).to have_selector(card_selector(task), count: 1)
  end

  %w[cards list].each do |view|
    describe "in the #{view} view" do
      before do
        user.update!(board_view: view)
        visit board_path(board)
        expect(page).to have_selector(".board-view[data-view='#{view}']")
      end

      it 'updates the count after deleting from the edit dialog and from the card menu' do
        expect_counts(2, 0, 0)

        delete_from_dialog(task_a)
        expect(page).to have_no_selector(card_selector(task_a))
        expect_counts(1, 0, 0)

        delete_from_card(task_b)
        expect(page).to have_no_selector(card_selector(task_b))
        expect_counts(0, 0, 0)
      end

      it 'moves the card from the edit dialog, updating both counts and the Done muting' do
        move_from_dialog(task_a, to: done)
        expect_card_in(task_a, done, muted: true)
        expect_counts(1, 0, 1)

        move_from_dialog(task_a, to: in_progress)
        expect_card_in(task_a, in_progress, muted: false)
        expect_counts(1, 1, 0)
      end
    end
  end

  describe 'ids with a task dialog open' do
    before do
      create(:note, folder: create(:folder, user: user))
      create(:note, folder: create(:folder, user: user))
      create(:board, user: user, name: 'Otro')
      visit board_path(board)
    end

    def duplicate_ids
      page.evaluate_script(<<~JS)
        Object.entries(
          Array.from(document.querySelectorAll('[id]')).reduce((seen, el) => {
            seen[el.id] = (seen[el.id] || 0) + 1
            return seen
          }, {})
        ).filter(([, count]) => count > 1).map(([id]) => id)
      JS
    end

    # The label texts whose control is not the field beside them.
    def misdirected_labels
      page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll('dialog.task-detail-dialog[open] label'))
          .filter((label) => label.control !== label.parentElement.querySelector('input, textarea, select'))
          .map((label) => label.textContent.trim())
      JS
    end

    def expect_unique_ids_and_own_labels
      expect(duplicate_ids).to eq([])
      expect(misdirected_labels).to eq([])
      within(dialog) { find('label', text: 'Nombre').click }
      expect(page.evaluate_script("document.activeElement.closest('dialog') !== null")).to be(true)
    end

    it 'keeps every id unique and each label on its own field in the edit dialog' do
      open_task(task_a)

      expect_unique_ids_and_own_labels
    end

    it 'keeps every id unique and each label on its own field in the creation dialog' do
      find("#add-task-#{todo.id} .add-task__trigger").click
      within("#add-task-#{todo.id}") { click_button 'Más opciones' }
      expect(page).to have_selector(dialog)

      expect_unique_ids_and_own_labels
    end
  end
end
