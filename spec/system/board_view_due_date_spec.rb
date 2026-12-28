# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B4, specs S2 (due date on the card, highlighted when overdue)
# and S7 (both board views).
RSpec.describe 'Board View task due date (B4)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task) { create(:task, column: todo, name: 'Renovar el dominio', due_on: Date.new(2020, 12, 15)) }
  let(:dialog) { 'dialog.task-detail-dialog[open]' }
  let(:overdue_red) { 'rgb(185, 28, 28)' }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    page.driver.browser.execute_cdp('Emulation.setEmulatedMedia',
                                    features: [{ name: 'prefers-color-scheme', value: 'light' }])
    login_as(user, password)
    visit board_path(board)
  end

  after do
    page.driver.browser.execute_cdp('Emulation.setTimezoneOverride', timezoneId: '')
    page.driver.browser.execute_cdp('Emulation.setEmulatedMedia', features: [])
  end

  def card(record = task) = find(".task-card[data-id='#{record.id}']")

  def due_color(record = task)
    page.evaluate_script('getComputedStyle(document.querySelector(arguments[0])).color',
                         ".task-card[data-id='#{record.id}'] .task-card__due")
  end

  def expect_due(text, record = task)
    expect(page).to have_selector(".task-card[data-id='#{record.id}'] .task-card__due", text: text, exact_text: true)
  end

  def open_task(name = 'Renovar el dominio')
    find('.task-card__name', text: name).click
    expect(page).to have_selector(dialog)
  end

  def save
    within(dialog) { click_button 'Guardar' }
    expect(page).to have_no_selector('dialog[open]')
  end

  def close_outside
    page.driver.browser.action.move_to_location(5, 5).click.perform
    expect(page).to have_no_selector('dialog[open]')
  end

  def switch_to_list
    find('.view-switcher__option', text: 'Lista').click
    expect(page).to have_selector(".board-view[data-view='list']")
  end

  def move_to(column)
    native_drag(card.native, find("#column-#{column.id}-tasks").native)
    expect(page).to have_selector("#column-#{column.id}-tasks .task-card[data-id='#{task.id}']")
  end

  %w[cards list].each do |view|
    describe "in the #{view} view" do
      before { switch_to_list if view == 'list' }

      it 'highlights an overdue date, except while the card is in Done, without a reload' do
        expect_due('Venció 15 dic 2020')
        expect(due_color).to eq(overdue_red)

        move_to(done)

        expect_due('15 dic 2020')
        expect(due_color).not_to eq(overdue_red)
        expect(card).to have_no_text('Venció')

        move_to(todo)

        expect_due('Venció 15 dic 2020')
        expect(due_color).to eq(overdue_red)
      end

      it 'is set, changed and cleared in the detail dialog' do
        open_task
        within(dialog) { fill_in 'Fecha límite', with: Date.new(2099, 12, 22) }
        save
        expect_due('22 dic 2099')

        open_task
        within(dialog) do
          expect(page).to have_field('Fecha límite', with: '2099-12-22')
          click_button 'Quitar fecha'
          expect(page).to have_field('Fecha límite', with: '')
        end
        save

        expect(card).to have_no_selector('.task-card__due')
        expect(task.reload.due_on).to be_nil
      end
    end
  end

  it 'never shows a card that loads in Done as overdue, nor its drag preview' do
    finished = create(:task, column: done, name: 'Hecha', due_on: Date.new(2020, 12, 10))
    visit board_path(board)

    expect_due('10 dic 2020', finished)
    expect(due_color(finished)).not_to eq(overdue_red)

    begin_native_drag(card(finished).native)

    # The preview is off screen, so WebDriver reports no text for it.
    expect(page.evaluate_script("document.querySelector('.sortable-drag-preview .task-card__due').innerText"))
      .to eq('10 dic 2020')
    complete_native_drag(card(finished).native)
  end

  it 'puts the date on the list row, between the name and the menu' do
    switch_to_list

    boxes = page.evaluate_script(<<~JS)
      ['.task-card__name', '.task-card__due', '.task-card__actions', '.task-card'].map(
        (selector) => document.querySelector(selector).getBoundingClientRect().toJSON())
    JS
    name, due, actions, row = boxes
    expect(due['left']).to be >= name['right']
    expect(due['right']).to be <= actions['left']
    expect((due['top'] + due['bottom']) / 2).to be_within(3).of((name['top'] + name['bottom']) / 2)
    expect(row['height']).to be <= 50
  end

  it 'still renames a dated card from its menu in the list view' do
    switch_to_list
    card.hover
    within(card) do
      find('.context-menu__trigger').click
      click_on 'Renombrar'
      find('.inline-form__input').set("Otro nombre\n")
    end

    expect(page).to have_selector('.task-card__name', text: 'Otro nombre')
    expect_due('Venció 15 dic 2020')
  end

  it 'is set from the creation dialog' do
    find("#add-task-#{todo.id} .add-task__trigger").click
    find("#add-task-#{todo.id} .composer__field").send_keys('Nueva')
    within("#add-task-#{todo.id}") { click_button 'Más opciones' }
    within(dialog) { fill_in 'Fecha límite', with: Date.new(2099, 1, 5) }
    save

    expect(page).to have_selector('.task-card', text: '5 ene 2099')
    expect(Task.find_by(name: 'Nueva').due_on).to eq(Date.new(2099, 1, 5))
  end

  describe 'the unsaved draft' do
    it 'keeps a changed or cleared date of the detail dialog after an outside click' do
      ['2099-12-22', ''].each do |value|
        open_task
        within(dialog) do
          value.empty? ? click_button('Quitar fecha') : fill_in('Fecha límite', with: Date.iso8601(value))
        end
        close_outside

        open_task

        within(dialog) do
          expect(page).to have_field('Fecha límite', with: value)
          expect(page).to have_selector('.task-detail-dialog__draft', text: 'Cambios sin guardar')
          click_button 'Cancelar'
        end
      end
      expect(task.reload.due_on).to eq(Date.new(2020, 12, 15))
    end

    it 'does not take a half-typed date for a cleared one' do
      open_task
      find("#{dialog} input[type='date']").send_keys(:delete)
      close_outside

      open_task

      expect(page).to have_field('Fecha límite', with: '2020-12-15')
      expect(page).to have_no_selector('.task-detail-dialog__draft')
    end

    it 'keeps the date of the creation dialog after an outside click' do
      2.times do |attempt|
        find("#add-task-#{todo.id} .add-task__trigger").click
        within("#add-task-#{todo.id}") { click_button 'Más opciones' }
        within(dialog) do
          if attempt.zero?
            fill_in 'Fecha límite', with: Date.new(2099, 1, 5)
          else
            expect(page).to have_field('Fecha límite', with: '2099-01-05')
          end
        end
        close_outside
      end
    end
  end

  # Picks a zone whose date differs from UTC's right now, so a server using its
  # own day would give a different label.
  describe "the browser's local day" do
    let(:zone) { Time.now.utc.hour >= 12 ? 'Pacific/Kiritimati' : 'Etc/GMT+12' }
    let(:local_today) { Time.now.in_time_zone(zone).to_date }

    it 'decides what "Hoy" is, already on the first page loaded in that zone' do
      expect(local_today).not_to eq(Time.now.utc.to_date)
      task.update!(due_on: local_today)
      page.driver.browser.execute_cdp('Emulation.setTimezoneOverride', timezoneId: zone)

      visit board_path(board)

      expect_due('Hoy')
    end
  end
end
