# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B10 (spec S10 "La manera de agregar tarjeta y columna, (un
# input ahi al aire) no me agrada tanto", mockup
# design/boards-redesign/04-agregar-en-el-lugar.html): adding a card or a
# column happens in a card-like composer, in place.
RSpec.describe 'Board View composers (B10, add card and column in place)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  def card_area(column)
    "#add-task-#{column.id}"
  end

  def open_card_composer(column = todo)
    find("#{card_area(column)} .add-task__trigger").click
    find("#{card_area(column)} .composer__field")
  end

  def open_column_composer
    find('#add-column-affordance .column__add-trigger').click
    find('#add-column-affordance .composer__field')
  end

  def slow_down_saves(model)
    allow_any_instance_of(model).to receive(:save!).and_wrap_original do |method, *args|
      sleep 0.5
      method.call(*args)
    end
  end

  def fail_saves(model)
    allow_any_instance_of(model).to receive(:save!)
      .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
  end

  def submit_twice(area)
    page.execute_script(<<~JS, area)
      const form = document.querySelector(arguments[0] + " form")
      form.requestSubmit()
      form.requestSubmit()
    JS
  end

  def card_names(column)
    page.all("#column-#{column.id}-tasks .task-card__name").map(&:text)
  end

  def expect_count(column, count)
    expect(page).to have_selector("#column-#{column.id}-count", text: /\A#{count}\z/)
  end

  describe 'the card composer' do
    before { visit board_path(board) }

    it 'replaces the trigger with a focused card-like composer' do
      field = open_card_composer

      expect(field.tag_name).to eq('textarea')
      expect(field['placeholder']).to eq('¿Qué hay que hacer?')
      expect(page).to have_selector("#{card_area(todo)} .composer__field:focus")
      expect(page).to have_no_selector("#{card_area(todo)} .add-task__trigger")
      within(card_area(todo)) do
        expect(page).to have_button('Agregar')
        expect(page).to have_selector('button[aria-label="Cancelar"]')
        expect(page).to have_button('Más opciones')
      end
    end

    it 'opens from the keyboard' do
      find("#{card_area(todo)} .add-task__trigger").send_keys(:enter)

      expect(page).to have_selector("#{card_area(todo)} .composer__field:focus")
    end

    it 'creates on Enter, appends, clears, stays focused and updates the count' do
      field = open_card_composer
      field.send_keys('Primera', :enter)

      expect(page).to have_selector('.task-card__name', text: 'Primera')
      expect_count(todo, 1)
      expect(page).to have_selector("#{card_area(todo)} .composer__field:focus")
      expect(field.value).to eq('')

      field.send_keys('Segunda', :enter)

      expect(page).to have_selector('.task-card__name', text: 'Segunda')
      expect_count(todo, 2)
      expect(card_names(todo)).to eq(%w[Primera Segunda])
      expect(todo.tasks.reload.map(&:name)).to eq(%w[Primera Segunda])
    end

    it 'creates from the "Agregar" button and returns focus to the field' do
      field = open_card_composer
      field.send_keys('Con botón')
      within(card_area(todo)) { click_button 'Agregar' }

      expect(page).to have_selector('.task-card__name', text: 'Con botón')
      expect(page).to have_selector("#{card_area(todo)} .composer__field:focus")
      expect(field.value).to eq('')
    end

    it 'does not submit on Shift+Enter and saves the name as a single line' do
      field = open_card_composer
      field.send_keys('Línea uno', %i[shift enter], 'línea dos')

      expect(field.value).to eq("Línea uno\nlínea dos")
      expect(todo.tasks.count).to eq(0)

      field.send_keys(:enter)

      expect(page).to have_selector('.task-card__name', text: 'Línea uno línea dos')
      expect(todo.tasks.reload.map(&:name)).to eq(['Línea uno línea dos'])
    end

    it 'closes on Esc, returning focus to the trigger' do
      field = open_card_composer
      field.send_keys('Borrador', :escape)

      expect(page).to have_no_selector("#{card_area(todo)} .composer__field")
      expect(page).to have_selector("#{card_area(todo)} .add-task__trigger:focus")
      expect(todo.tasks.count).to eq(0)
      expect(open_card_composer.value).to eq('')
    end

    it 'closes on the close button, returning focus to the trigger' do
      open_card_composer.send_keys('Borrador')
      find("#{card_area(todo)} button[aria-label='Cancelar']").click

      expect(page).to have_no_selector("#{card_area(todo)} .composer__field")
      expect(page).to have_selector("#{card_area(todo)} .add-task__trigger:focus")
      expect(todo.tasks.count).to eq(0)
    end

    it 'creates nothing for a blank name and stays open' do
      field = open_card_composer
      field.send_keys(:enter)
      field.send_keys('   ', :enter)
      within(card_area(todo)) { click_button 'Agregar' }

      expect(page).to have_selector("#{card_area(todo)} .composer__field:focus")
      expect(page).to have_no_selector('.task-card')
      expect(todo.tasks.count).to eq(0)
    end

    it 'keeps only one composer open' do
      open_card_composer(todo)
      open_card_composer(in_progress)

      expect(page).to have_selector('.composer__field', count: 1)
      expect(page).to have_selector("#{card_area(todo)} .add-task__trigger")

      open_column_composer

      expect(page).to have_selector('.composer__field', count: 1)
      expect(page).to have_selector("#{card_area(in_progress)} .add-task__trigger")

      open_card_composer(todo)

      expect(page).to have_selector('.composer__field', count: 1)
      expect(page).to have_selector('#add-column-affordance .column__add-trigger')
    end

    it 'creates one card when submitted again while the request is in flight' do
      slow_down_saves(Task)
      open_card_composer.send_keys('Una sola')

      submit_twice(card_area(todo))

      expect(page).to have_selector('.task-card__name', text: 'Una sola')
      expect_count(todo, 1)
      expect(todo.tasks.count).to eq(1)
    end

    it 'keeps what is typed while a request is in flight' do
      slow_down_saves(Task)
      field = open_card_composer
      field.send_keys('Primera', :enter)
      field.send_keys('Segunda', :enter)

      expect(page).to have_selector('.task-card__name', text: 'Primera')
      expect(field.value).to eq('Segunda')
      expect(todo.tasks.count).to eq(1)
    end

    it 'keeps the typed text and shows an error when the server fails' do
      fail_saves(Task)
      field = open_card_composer
      field.send_keys('No se guarda', :enter)

      expect(page).to have_selector("#{card_area(todo)} .composer__error",
                                    text: 'No se pudo agregar la tarjeta. Inténtalo de nuevo.')
      expect(field.value).to eq('No se guarda')
      expect(page).to have_no_selector('.task-card')
      expect(page).to have_current_path(board_path(board))
    end

    it 'keeps the typed text and shows an error when the column no longer exists' do
      field = open_card_composer
      todo.destroy!
      field.send_keys('Huérfana', :enter)

      expect(page).to have_selector("#{card_area(todo)} .composer__error", text: 'No se pudo agregar la tarjeta')
      expect(field.value).to eq('Huérfana')
    end

    it 'keeps the typed text and shows an error on a network failure' do
      field = open_card_composer
      page.execute_script('window.fetch = () => Promise.reject(new TypeError("offline"))')
      field.send_keys('Sin red', :enter)

      expect(page).to have_selector("#{card_area(todo)} .composer__error", text: 'No se pudo agregar la tarjeta')
      expect(field.value).to eq('Sin red')
    end
  end

  describe '"Más opciones"' do
    let(:dialog) { 'dialog.task-detail-dialog[open]' }

    before { visit board_path(board) }

    def open_options(name)
      open_card_composer.send_keys(name)
      within(card_area(todo)) { click_button 'Más opciones' }
      # Turbo applies `autofocus` just after the frame renders: typing before
      # that would have the focus taken away mid-word.
      expect(page).to have_selector('#new_task_name:focus')
    end

    it 'opens a creation dialog prefilled with the name and column, creating nothing' do
      open_options('Con detalle')

      within(dialog) do
        expect(page).to have_selector('h2', text: 'Nueva tarea')
        expect(page).to have_field('Nombre', with: 'Con detalle')
        expect(page).to have_field('Descripción', with: '')
        expect(page).to have_select('Columna', selected: 'To Do')
        expect(page).to have_no_link('Eliminar tarea')
      end
      expect(page).to have_no_selector("#{card_area(todo)} .composer__field")
      expect(Task.count).to eq(0)
    end

    it 'creates nothing when cancelled and can be opened again' do
      open_options('Descartada')
      within(dialog) { click_button 'Cancelar' }

      expect(page).to have_no_selector(dialog)
      expect(page).to have_selector("#{card_area(todo)} .add-task__trigger:focus")
      expect(Task.count).to eq(0)

      open_options('Descartada')

      within(dialog) { expect(page).to have_field('Nombre', with: 'Descartada') }
    end

    it 'creates the card in the chosen column with correct counts' do
      create(:task, column: in_progress, name: 'Ya estaba')
      visit board_path(board)
      open_options('Movida')

      within(dialog) do
        fill_in 'Descripción', with: 'Con descripción'
        select 'In Progress', from: 'Columna'
        click_button 'Guardar'
      end

      expect(page).to have_no_selector(dialog)
      expect(page).to have_selector("#column-#{in_progress.id}-tasks .task-card__name", text: 'Movida')
      expect_count(in_progress, 2)
      expect_count(todo, 0)
      expect(card_names(in_progress)).to eq(['Ya estaba', 'Movida'])
      expect(Task.find_by(name: 'Movida'))
        .to have_attributes(column_id: in_progress.id, description: 'Con descripción')
      expect(page).to have_selector("#{card_area(todo)} .add-task__trigger:focus")
    end

    it 'creates nothing for a blank name' do
      open_options('   ')
      within(dialog) { click_button 'Guardar' }

      expect(page).to have_selector(dialog)
      expect(Task.count).to eq(0)
    end

    it 'creates one card when submitted again while the request is in flight' do
      slow_down_saves(Task)
      open_options('Una vez')

      submit_twice(dialog)

      expect(page).to have_no_selector(dialog)
      expect(page).to have_selector('.task-card__name', text: 'Una vez')
      expect(Task.count).to eq(1)
    end

    it 'keeps the typed values and shows an error when saving fails' do
      fail_saves(Task)
      open_options('Falla')

      within(dialog) do
        fill_in 'Descripción', with: 'Sigue aquí'
        click_button 'Guardar'

        expect(page).to have_selector('.task-detail-dialog__error', text: 'No se pudo guardar')
        expect(page).to have_field('Nombre', with: 'Falla')
        expect(page).to have_field('Descripción', with: 'Sigue aquí')
      end
      expect(Task.count).to eq(0)
    end

    it 'keeps the typed values and shows an error when the chosen column no longer exists' do
      open_options('Sin destino')
      within(dialog) { select 'In Progress', from: 'Columna' }
      in_progress.destroy!

      within(dialog) do
        click_button 'Guardar'

        expect(page).to have_selector('.task-detail-dialog__error', text: 'No se pudo guardar')
        expect(page).to have_field('Nombre', with: 'Sin destino')
      end
      expect(Task.count).to eq(0)
    end
  end

  describe 'the column composer' do
    it 'sits as a slot at the end of the columns row, not in the header' do
      visit board_path(board)

      expect(page).to have_no_selector('.board-view__header .column__add-trigger')
      expect(page).to have_selector('.board-view__columns > #add-column-affordance:last-child .column__add-trigger')
    end

    it 'turns into a composer in place, without "Más opciones"' do
      visit board_path(board)

      field = open_column_composer

      expect(field['placeholder']).to eq('Nombre de la columna')
      expect(page).to have_selector('#add-column-affordance .composer__field:focus')
      expect(page).to have_no_selector('#add-column-affordance .column__add-trigger')
      within('#add-column-affordance') do
        expect(page).to have_button('Crear columna')
        expect(page).to have_selector('button[aria-label="Cancelar"]')
        expect(page).to have_no_button('Más opciones')
      end
    end

    it 'adds the column at the end and brings the slot back, focused, after it' do
      visit board_path(board)

      open_column_composer.send_keys('Review', :enter)

      expect(page).to have_selector('.column__name', text: 'Review')
      expect(page.all('.column__name').map(&:text).last).to eq('Review')
      expect(page).to have_selector('#add-column-affordance:last-child .column__add-trigger:focus')
      expect(page).to have_no_selector('.composer__field')

      review = board.columns.reload.last
      field = open_card_composer(review)
      field.send_keys('En la nueva', :enter)

      expect(page).to have_selector("#column-#{review.id}-tasks .task-card__name", text: 'En la nueva')
      expect_count(review, 1)
    end

    it 'keeps the slot visible after adding to an overflowing board' do
      create_list(:column, 3, board: board)
      visit board_path(board)

      open_column_composer.send_keys('Última', :enter)

      expect(page).to have_selector('.column__name', text: 'Última')
      expect(page).to have_selector('#add-column-affordance .column__add-trigger:focus')
      visible = page.evaluate_script(<<~JS)
        (() => {
          const slot = document.querySelector('#add-column-affordance').getBoundingClientRect()
          const view = document.querySelector('.board-view').getBoundingClientRect()
          return slot.left >= view.left - 1 && slot.right <= view.right + 1
        })()
      JS
      expect(visible).to be(true)
    end

    it 'closes on Esc or the close button, returning focus to the trigger' do
      visit board_path(board)

      open_column_composer.send_keys('Borrador', :escape)

      expect(page).to have_selector('#add-column-affordance .column__add-trigger:focus')

      open_column_composer
      find('#add-column-affordance button[aria-label="Cancelar"]').click

      expect(page).to have_selector('#add-column-affordance .column__add-trigger:focus')
      expect(board.columns.count).to eq(3)
    end

    it 'creates nothing for a blank name and stays open' do
      visit board_path(board)

      open_column_composer.send_keys('  ', :enter)

      expect(page).to have_selector('#add-column-affordance .composer__field:focus')
      expect(board.columns.count).to eq(3)
    end

    it 'creates one column when submitted again while the request is in flight' do
      visit board_path(board)
      slow_down_saves(Column)
      open_column_composer.send_keys('Review')

      submit_twice('#add-column-affordance')

      expect(page).to have_selector('.column__name', text: 'Review')
      expect(page).to have_selector('#add-column-affordance .column__add-trigger')
      expect(board.columns.reload.count).to eq(4)
    end

    it 'keeps the typed text and shows an error when the server fails' do
      visit board_path(board)
      fail_saves(Column)
      field = open_column_composer
      field.send_keys('Review', :enter)

      expect(page).to have_selector('#add-column-affordance .composer__error',
                                    text: 'No se pudo crear la columna. Inténtalo de nuevo.')
      expect(field.value).to eq('Review')
      expect(board.columns.count).to eq(3)
    end

    it 'works on a board with no columns' do
      board.columns.destroy_all
      visit board_path(board)

      open_column_composer.send_keys('Primera', :enter)

      expect(page).to have_selector('.column__name', text: 'Primera')
      expect(page).to have_selector('#add-column-affordance:last-child .column__add-trigger')
    end
  end

  # S13: "cerrarlo cuando pierda el foco". Closing this way keeps the typed
  # text as a draft; Esc and the close button still discard it.
  describe 'closing when focus leaves (S13)' do
    let(:card_panel) { "#{card_area(todo)} .composer__field" }

    def click_outside
      find('.board-view__title').click
    end

    def press_and_hold(element)
      page.driver.browser.action.click_and_hold(element.native).perform
    end

    def release_on(element)
      page.driver.browser.action.move_to(element.native).release.perform
    end

    def focused?(element)
      page.evaluate_script('document.activeElement === arguments[0]', element)
    end

    before { visit board_path(board) }

    it 'closes the card composer on a click outside, keeping a draft and creating nothing' do
      open_card_composer.send_keys('Borrador')

      click_outside

      expect(page).to have_no_selector(card_panel)
      expect(page).to have_selector("#{card_area(todo)} .add-task__trigger")
      expect(page).to have_no_selector("#{card_area(todo)} .add-task__trigger:focus")
      expect(todo.tasks.count).to eq(0)
      expect(open_card_composer.value).to eq('Borrador')
    end

    it 'closes the column composer on a click outside, keeping a draft and creating nothing' do
      open_column_composer.send_keys('Revisión')

      click_outside

      expect(page).to have_no_selector('#add-column-affordance .composer__field')
      expect(page).to have_selector('#add-column-affordance .column__add-trigger')
      expect(board.columns.count).to eq(3)
      expect(open_column_composer.value).to eq('Revisión')
    end

    it 'keeps a draft when another composer is opened' do
      open_card_composer(todo).send_keys('Para después')
      open_card_composer(in_progress)

      expect(page).to have_selector('.composer__field', count: 1)
      expect(open_card_composer(todo).value).to eq('Para después')
    end

    it 'discards a restored draft with the close button' do
      open_card_composer.send_keys('Borrador')
      click_outside
      open_card_composer
      find("#{card_area(todo)} button[aria-label='Cancelar']").click

      expect(open_card_composer.value).to eq('')
    end

    it 'stays open while Tab moves through its buttons and closes when Tab leaves' do
      field = open_card_composer
      field.send_keys('Borrador', :tab)

      expect(page).to have_selector("#{card_area(todo)} .composer__submit:focus")
      page.send_keys(:tab)
      expect(page).to have_selector("#{card_area(todo)} .composer__close:focus")
      page.send_keys(:tab)
      expect(page).to have_selector("#{card_area(todo)} .composer__more:focus")

      page.send_keys(:tab)

      expect(page).to have_no_selector(card_panel)
      expect(open_card_composer.value).to eq('Borrador')
    end

    it 'closes the column composer on Shift+Tab out of it' do
      open_column_composer.send_keys(%i[shift tab])

      expect(page).to have_no_selector('#add-column-affordance .composer__field')
    end

    # Safari on macOS does not focus a clicked button, so a button must never
    # take the focus away from the field in the first place.
    it 'keeps the focus in the field while a button or the card itself is pressed' do
      field = open_card_composer
      targets = ['.composer__submit', '.composer__close', '.composer__more'].map do |selector|
        find("#{card_area(todo)} #{selector}")
      end
      targets << find("#{card_area(todo)} .composer__actions")

      targets.each do |target|
        press_and_hold(target)
        expect(focused?(field)).to be(true)
        release_on(field)
      end

      expect(page).to have_selector(card_panel)
      expect(todo.tasks.count).to eq(0)
    end

    it 'stays open when only the window loses focus' do
      field = open_card_composer
      page.execute_script("arguments[0].dispatchEvent(new FocusEvent('focusout', { bubbles: true }))", field)

      sleep 0.2
      expect(page).to have_selector("#{card_area(todo)} .composer__field:focus")
    end

    it 'does not swallow the click that closes it when the layout moves (stacked columns)' do
      page.driver.browser.manage.window.resize_to(900, 900)
      open_card_composer(todo)

      find("#{card_area(in_progress)} .add-task__trigger").click

      expect(page).to have_selector("#{card_area(in_progress)} .composer__field:focus")
      expect(page).to have_no_selector(card_panel)
    end

    it 'opens the card clicked while the column composer is open' do
      create(:task, column: board.columns.find_by(name: 'Done'), name: 'Hecha')
      visit board_path(board)
      open_column_composer

      find('.task-card__name', text: 'Hecha').click

      expect(page).to have_selector('dialog.task-detail-dialog[open]')
      expect(page).to have_no_selector('#add-column-affordance .composer__field')
    end

    it 'stays open while a request is in flight, then closes once it succeeds' do
      slow_down_saves(Task)
      open_card_composer.send_keys('En vuelo', :enter)

      click_outside

      expect(page).to have_selector(card_panel)
      expect(page).to have_selector('.task-card__name', text: 'En vuelo')
      expect(page).to have_no_selector(card_panel)
      expect(todo.tasks.count).to eq(1)
    end

    it 'keeps the text and the error on screen when a request fails after focus left' do
      allow_any_instance_of(Task).to receive(:save!) do
        sleep 0.5
        raise ActiveRecord::StatementInvalid, 'stub: connection dropped'
      end
      field = open_card_composer
      field.send_keys('No se guarda', :enter)

      click_outside

      expect(page).to have_selector("#{card_area(todo)} .composer__error", text: 'No se pudo agregar la tarjeta')
      expect(field.value).to eq('No se guarda')

      click_outside

      expect(page).to have_selector(card_panel)
      expect(field.value).to eq('No se guarda')
    end
  end

  describe 'composer buttons in a narrow column (S13)' do
    it 'keeps Agregar, close and Más opciones on one row at the 250px column minimum' do
      create_list(:column, 3, board: board)
      page.driver.browser.manage.window.resize_to(1280, 900)
      visit board_path(board)
      expect(find(".column[data-id='#{todo.id}']")['offsetWidth'].to_i).to eq(250)

      open_card_composer

      boxes = page.evaluate_script(<<~JS, card_area(todo))
        ['.composer', '.composer__submit', '.composer__close', '.composer__more'].map((selector) => {
          const element = document.querySelector(arguments[0] + ' ' + selector)
          const { top, bottom, left, right } = element.getBoundingClientRect()
          return { top, bottom, left, right, clipped: element.scrollWidth > element.clientWidth }
        })
      JS
      composer, *buttons = boxes
      centers = buttons.map { |box| ((box['top'] + box['bottom']) / 2.0).round }
      expect(centers.uniq.size).to eq(1)
      expect(buttons.each_cons(2).all? { |a, b| a['right'] <= b['left'] }).to be(true)
      expect(buttons.last['right']).to be <= composer['right'] - 1
      expect(buttons.pluck('clipped')).to eq([false, false, false])
    end
  end
end
