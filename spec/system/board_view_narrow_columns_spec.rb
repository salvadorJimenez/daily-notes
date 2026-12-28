# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B9 (S9 "que el ancho de las columnas sea un poco mas pequeño
# para que quepan almenoz unas 8 columnas a la vista"): cards view columns are
# about 200px wide, and everything inside them fits at the minimum width.
RSpec.describe 'Board View narrow columns (B9)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done
  let!(:todo) { board.columns.find_by(name: 'To Do') }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1920, 1080)
    login_as(user, password)
  end

  def resize(width, height = 1080)
    page.driver.browser.manage.window.resize_to(width, height)
    expect(page.evaluate_script('window.innerWidth')).to eq(width)
  end

  def column_widths
    page.all('.column[data-id]').map { |el| el['offsetWidth'].to_i }
  end

  # How many columns are entirely inside the board area without scrolling.
  def columns_in_view
    page.evaluate_script(<<~JS)
      (() => {
        const view = document.querySelector('.board-view')
        const right = view.getBoundingClientRect().left + view.clientWidth
        return [...view.querySelectorAll('.column')].filter((c) => c.getBoundingClientRect().right <= right + 0.5).length
      })()
    JS
  end

  def board_scrolls?
    page.evaluate_script(
      "(() => { const el = document.querySelector('.board-view'); return el.scrollWidth > el.clientWidth })()"
    )
  end

  def style_of(selector, property)
    page.evaluate_script('getComputedStyle(document.querySelector(arguments[0]))[arguments[1]]', selector, property)
  end

  # The elements under `selector` that stick out of it or cut their own text.
  # The card description is left out: it is clamped to 2 lines on purpose.
  def misfits(selector) # rubocop:disable Metrics/MethodLength -- one in-browser script
    page.evaluate_script(<<~JS, selector)
      (() => {
        const root = document.querySelector(arguments[0])
        const box = root.getBoundingClientRect()
        const skip = '.task-card__description, .task-card__sr, .task-card__overlay-link, svg *'
        return [...root.querySelectorAll('*')].filter((el) => !el.matches(skip) && el.getClientRects().length)
          .filter((el) => {
            const r = el.getBoundingClientRect()
            const outside = r.left < box.left - 0.5 || r.right > box.right + 0.5
            const cut = el.clientWidth > 0 && el.scrollWidth > el.clientWidth + 1 &&
              !el.matches('input, textarea') && !el.querySelector('.task-card__sr')
            return outside || cut
          })
          .map((el) => `${el.tagName.toLowerCase()}.${el.getAttribute('class')} ${el.textContent.trim().slice(0, 30)}`)
      })()
    JS
  end

  def button_boxes(area, selectors)
    page.evaluate_script(<<~JS, area, selectors)
      arguments[1].map((selector) => {
        const element = document.querySelector(arguments[0] + ' ' + selector)
        const { top, bottom, left, right, height } = element.getBoundingClientRect()
        const range = document.createRange()
        range.selectNodeContents(element)
        return { top, bottom, left, right, height, lines: range.getClientRects().length,
                 clipped: element.scrollWidth > element.clientWidth }
      })
    JS
  end

  # Side by side on one line, inside the composer.
  def expect_in_a_row(composer, buttons) # rubocop:disable Metrics/AbcSize
    centers = buttons.map { |box| ((box['top'] + box['bottom']) / 2.0).round }
    edges = [composer['left'] + 1, *buttons.flat_map { |box| box.values_at('left', 'right') }, composer['right'] - 1]

    expect(centers.uniq.size).to eq(1)
    expect(edges).to eq(edges.sort)
  end

  def expect_one_row(area, selectors)
    composer, *buttons = button_boxes(area, ['.composer', *selectors])
    expect_in_a_row(composer, buttons)
    expect(buttons.pluck('clipped')).to all(be(false))
    expect(buttons.pluck('lines')).to all(eq(1))
  end

  describe 'how many columns are in view' do
    it 'shows 8 columns without horizontal scroll on a 1920px window with the default sidebar' do
      create_list(:column, 5, board: board)
      resize(1920)
      visit board_path(board)

      expect(find('#app-sidebar')['offsetWidth'].to_i).to eq(260)
      expect(column_widths).to all(be_between(188, 200))
      expect(columns_in_view).to eq(8)
    end

    it 'shows fewer on a 1280px window, at the minimum width, with horizontal scroll' do
      create_list(:column, 5, board: board)
      resize(1280, 900)
      visit board_path(board)

      expect(column_widths).to all(eq(188))
      expect(columns_in_view).to be_between(4, 5)
      expect(board_scrolls?).to be(true)
    end

    it 'grows few columns up to 260px' do
      resize(1920)
      visit board_path(board)

      expect(column_widths).to eq([260, 260, 260])
    end
  end

  describe 'everything fits at the minimum width' do
    let!(:long_column) { create(:column, board: board, name: 'Pendiente de revisión del cliente') }
    let!(:card) do
      create(:task, column: todo, name: 'Internacionalización_de_la_aplicación_completa con texto',
                    description: 'Palabra ' * 30, due_on: Date.new(Date.current.year - 1, 12, 28))
    end

    before do
      create_list(:column, 4, board: board)
      card.labels << create(:label, board: board, name: 'Documentaciónpendienteurgente', color: 'amber')
      card.labels << create(:label, board: board, name: 'Muy urgente para el cliente', color: 'red')
      create_list(:checklist_item, 2, task: card, done: true)
      create_list(:checklist_item, 3, task: card)
      resize(1280, 900)
      visit board_path(board)
      expect(column_widths.uniq).to eq([188])
    end

    it 'keeps the card, its pills, date and checklist progress inside the column' do
      within("#task_#{card.id}") do
        expect(page).to have_selector('.label-pill', count: 2)
        expect(page).to have_selector('.task-card__due', text: "Venció 28 dic #{Date.current.year - 1}")
        expect(page).to have_selector('.task-card__checklist-count', text: '2/5')
      end

      expect(misfits("#column_#{todo.id}")).to eq([])
    end

    it 'keeps the column headers, their menus and their names whole' do
      board.columns.each { |column| expect(misfits("#column_#{column.id}")).to eq([]) }

      name = find("#column_#{board.columns.find_by(name: 'In Progress').id} .column__name")
      expect(name['offsetHeight'].to_i).to be <= 24
      expect(find("#column_#{long_column.id} .column__name")['offsetHeight'].to_i).to be > 24
    end

    it 'keeps Agregar, close and Más opciones on one row, whole' do
      find("#add-task-#{todo.id} .add-task__trigger").click

      expect_one_row("#add-task-#{todo.id}", %w[.composer__submit .composer__close .composer__more])
      expect(misfits("#column_#{todo.id}")).to eq([])
    end

    it 'keeps the add-column slot and its composer whole' do
      expect(find('#add-column-affordance')['offsetWidth'].to_i).to be_between(188, 190)
      expect(misfits('#add-column-affordance')).to eq([])

      find('#add-column-affordance .column__add-trigger').click

      expect(find('#add-column-affordance')['offsetWidth'].to_i).to eq(188)
      expect_one_row('#add-column-affordance', %w[.composer__submit .composer__close])
      expect(misfits('#add-column-affordance')).to eq([])
    end
  end

  describe 'other layouts keep their sizes' do
    it 'leaves the list view rows full width, with its spacing and one-line column names' do
      user.update!(board_view: 'list')
      resize(1920)
      visit board_path(board)

      expect(column_widths).to all(eq(980))
      expect(style_of('.board-view__columns', 'rowGap')).to eq('20px')
      expect(style_of('.column__name', 'whiteSpace')).to eq('nowrap')
      expect(style_of('.column__header', 'columnGap')).to eq('8px')
    end

    it 'leaves the narrow stacked layout as it was' do
      resize(900, 900)
      visit board_path(board)

      expect(style_of('.board-view__columns', 'flexDirection')).to eq('column')
      expect(style_of('.board-view__columns', 'rowGap')).to eq('24px')
      expect(style_of('.column__name', 'whiteSpace')).to eq('nowrap')
      expect(style_of('.column__header', 'columnGap')).to eq('8px')
      expect(column_widths).to all(be > 400)
    end
  end
end
