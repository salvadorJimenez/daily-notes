# frozen_string_literal: true

require 'rails_helper'

# WU2 board-view (spec: board-view, boards-crud "Inline board creation",
# "Inline column creation"). Real browser driver required: inline "+"
# affordances and typed input + Enter-to-confirm are real DOM/JS
# interactions a `:rack_test` driver cannot exercise.
RSpec.describe 'Board View (Kanban render, append-only column/card creation)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  describe 'sidebar board list navigates into the kanban view' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it 'opens the board when its sidebar row is clicked' do
      visit root_path

      find('.note__link', text: 'Sprint 12').click

      expect(page).to have_selector('.column__name', text: 'To Do')
      expect(page).to have_selector('.column__name', text: 'In Progress')
      expect(page).to have_selector('.column__name', text: 'Done')
    end
  end

  describe 'inline board creation (spec: boards-crud "Inline board creation")' do
    it 'creates a board with a typed name, seeded with 3 starter columns' do
      visit root_path

      find('.sidebar-section.tableros .sidebar-section__add').click
      field = find('.board--inline-form .inline-form__input')
      field.set('Sprint 12')
      field.send_keys(:enter)

      expect(page).to have_selector('.note__link', text: 'Sprint 12')

      find('.note__link', text: 'Sprint 12').click

      expect(page).to have_selector('.column__name', text: 'To Do')
      expect(page).to have_selector('.column__name', text: 'In Progress')
      expect(page).to have_selector('.column__name', text: 'Done')
    end
  end

  describe 'unlimited columns render in order (spec: board-view "Columns render left-to-right in position order")' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it 'renders all columns left to right in position order' do
      visit board_path(board)

      names = page.all('.column__name').map(&:text)
      expect(names).to eq(['To Do', 'In Progress', 'Done'])
    end
  end

  describe 'append-only column creation (spec: board-view "Add-column affordance appends a new column")' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it 'appends a new column at the end of the row' do
      visit board_path(board)

      find('.column__add-trigger').click
      field = find('.column__add-form .inline-form__input')
      field.set('Review')
      field.send_keys(:enter)

      # Wait for the async turbo_stream append before reading DOM order —
      # `page.all` does not auto-wait the way `have_selector` does.
      expect(page).to have_selector('.column__name', text: 'Review')
      names = page.all('.column__name').map(&:text)
      expect(names.last).to eq('Review')
    end
  end

  describe 'inline quick-add for task cards (spec: board-view "Inline quick-add for task cards per column")' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it 'creates a name-only task card in the target column, no modal' do
      visit board_path(board)

      column = find('.column', text: 'To Do')
      column.find('.add-task__trigger').click
      field = column.find('.add-task__form .inline-form__input')
      field.set('Revisar PR')
      field.send_keys(:enter)

      expect(column).to have_selector('.task-card__name', text: 'Revisar PR')
    end
  end
end
