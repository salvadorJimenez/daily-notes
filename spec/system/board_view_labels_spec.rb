# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B5, specs S3 (color labels on cards), S15 (each board has its
# own) and S7 (both board views).
RSpec.describe 'Board View color labels (B5)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task) { create(:task, column: todo, name: 'Renovar el dominio', description: 'Antes de enero') }
  let!(:urgent) { create(:label, board: board, name: 'Urgente', color: 'red') }
  let!(:study) { create(:label, board: board, name: 'Estudio', color: 'blue') }
  let(:dialog) { 'dialog.task-detail-dialog[open]' }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    page.driver.browser.execute_cdp('Emulation.setEmulatedMedia',
                                    features: [{ name: 'prefers-color-scheme', value: 'light' }])
    login_as(user, password)
    visit board_path(board)
  end

  after { page.driver.browser.execute_cdp('Emulation.setEmulatedMedia', features: []) }

  def card(record = task) = find(".task-card[data-id='#{record.id}']")

  def expect_pills(*names, on: task)
    selector = ".task-card[data-id='#{on.id}'] .task-card__labels .label-pill"
    return expect(page).to have_no_selector(selector) if names.empty?

    expect(page).to have_selector(selector, count: names.size)
    expect(all(selector).map(&:text)).to eq(names)
  end

  def open_task(name = 'Renovar el dominio')
    find('.task-card__name', text: name).click
    expect(page).to have_selector(dialog)
  end

  def open_creation(name)
    find("#add-task-#{todo.id} .add-task__trigger").click
    find("#add-task-#{todo.id} .composer__field").send_keys(name)
    within("#add-task-#{todo.id}") { click_button 'Más opciones' }
    expect(page).to have_selector('#new_task_name:focus')
  end

  def save
    within(dialog) { click_button 'Guardar' }
    expect(page).to have_no_selector('dialog[open]')
  end

  def close_outside
    page.driver.browser.action.move_to_location(5, 5).click.perform
    expect(page).to have_no_selector('dialog[open]')
  end

  def option(name) = find("#{dialog} .label-option", text: name)
  def option_box(name) = option(name).find('input', visible: :all)

  def expect_checked(name, checked: true)
    expect(page).to have_selector("#{dialog} .label-option", text: name)
    expect(option_box(name).checked?).to be(checked)
  end

  def open_editor
    within(dialog) { click_button 'Editar etiquetas' }
    expect(page).to have_selector("#{dialog} .task-labels__editor")
  end

  def editor_row(label) = find("#{dialog} #label-editor-#{label.id}")

  def new_row = find("#{dialog} .task-labels__new")

  def create_label(name, color)
    within(new_row) do
      find('input[type="text"]').set(name)
      find('select').select(color)
      click_button 'Crear etiqueta'
    end
  end

  def edit_task
    within(dialog) do
      fill_in 'Descripción', with: 'Sin guardar'
      select 'Done', from: 'Columna'
    end
  end

  def expect_unsaved_edits
    within(dialog) do
      expect(page).to have_field('Descripción', with: 'Sin guardar')
      expect(page).to have_select('Columna', selected: 'Done')
    end
    expect(task.reload).to have_attributes(description: 'Antes de enero', column_id: todo.id)
  end

  def switch_to_list
    find('.view-switcher__option', text: 'Lista').click
    expect(page).to have_selector(".board-view[data-view='list']")
  end

  def box(selector)
    page.evaluate_script('document.querySelector(arguments[0]).getBoundingClientRect().toJSON()', selector)
  end

  it 'creates a label in the dialog without losing edits, and assigns it with Save' do
    open_task
    edit_task
    option('Estudio').click
    open_editor

    create_label(' Idea ', 'Violeta')

    expect_checked('Idea', checked: false)
    expect_checked('Estudio')
    expect_unsaved_edits
    expect(new_row.find('input[type="text"]').value).to eq('')
    expect(board.labels.find_by(name: 'Idea').color).to eq('violet')

    option('Idea').click
    expect(task.reload.labels).to be_empty
    save

    expect_pills('Estudio', 'Idea')
    expect(task.reload.shown_labels.map(&:name)).to eq(%w[Estudio Idea])
  end

  it 'creates a label with Enter in its name, without saving the task' do
    open_task
    edit_task
    open_editor

    new_row.find('input[type="text"]').send_keys('Casa', :enter)

    expect_checked('Casa', checked: false)
    expect(page).to have_selector(dialog)
    expect_unsaved_edits
  end

  it 'says why a label was rejected, keeping the edits and what was typed' do
    open_task
    edit_task
    open_editor

    create_label('urgente', 'Verde')

    expect(page).to have_selector("#{dialog} .task-labels__error",
                                  text: 'Ya hay una etiqueta con ese nombre en este tablero.')
    expect(new_row.find('input[type="text"]').value).to eq('urgente')
    expect_unsaved_edits
    expect(board.labels.count).to eq(2)
  end

  it 'keeps the edits when the request fails' do
    open_task
    edit_task
    open_editor
    page.execute_script('window.fetch = () => Promise.reject(new TypeError("offline"))')

    create_label('Idea', 'Verde')

    expect(page).to have_selector("#{dialog} .task-labels__error", text: 'No se pudo guardar la etiqueta.')
    expect_unsaved_edits
  end

  %w[cards list].each do |view|
    describe "in the #{view} view" do
      let!(:other) { create(:task, column: done, name: 'Otra', chosen_labels: [urgent]) }

      before do
        task.update!(chosen_labels: [study, urgent])
        visit board_path(board)
        switch_to_list if view == 'list'
      end

      it 'updates the cards when a label is renamed and recolored, without a reload' do
        page.execute_script('window.notReloaded = true')
        open_task
        edit_task
        option('Urgente').click
        open_editor

        within(editor_row(urgent)) do
          find('input[type="text"]').set('Ya')
          find('select').select('Ámbar')
          click_button 'Aplicar'
        end

        [task, other].each do |record|
          expect(page).to have_selector(".task-card[data-id='#{record.id}'] .label-pill--amber", text: 'Ya')
        end
        expect_pills('Ya', 'Estudio')
        expect_checked('Ya', checked: false)
        expect(page).to have_selector("#{dialog} #label-editor-#{urgent.id} button:focus", text: 'Aplicar')
        expect_unsaved_edits
        expect(page.evaluate_script('window.notReloaded')).to be(true)
      end

      it 'deletes a label after confirming how many cards use it, keeping the cards and the edits' do
        open_task
        edit_task
        open_editor

        within(editor_row(urgent)) { click_link 'Eliminar' }
        expect(page).to have_selector('dialog.delete-dialog[open]', text: 'La usan 2 tarjetas.')
        within('dialog.delete-dialog') { click_button 'Cancelar' }
        expect(urgent.reload).to be_persisted

        within(editor_row(urgent)) { click_link 'Eliminar' }
        within('dialog.delete-dialog[open]') { click_button 'Eliminar' }

        expect(page).to have_no_selector('dialog.delete-dialog[open]')
        expect(page).to have_no_selector("#{dialog} .label-option", text: 'Urgente')
        expect_pills('Estudio')
        expect_pills(on: other)
        expect_unsaved_edits
        save
        expect(page).to have_selector('.task-card', count: 2)
        expect_pills('Estudio')
      end
    end
  end

  it 'assigns labels in the creation dialog, saved with Guardar' do
    open_creation('Nueva')
    option('Urgente').click
    expect(within(dialog) { page.has_no_button?('Editar etiquetas') }).to be(true)
    expect(Task.count).to eq(1)
    save

    expect(page).to have_selector('.task-card', text: 'Nueva')
    expect_pills('Urgente', on: Task.find_by(name: 'Nueva'))
  end

  it 'toggles with the keyboard and marks the selection with more than color' do
    open_task
    mark = lambda do
      page.evaluate_script(<<~JS, "#label-option-pill-#{urgent.id}")
        getComputedStyle(document.querySelector(arguments[0]), '::before').content
      JS
    end
    expect(mark.call).to eq('none')

    option_box('Urgente').send_keys(:space)

    expect_checked('Urgente')
    expect(mark.call).to include('✓')
    expect(page.evaluate_script('document.activeElement.value')).to eq(urgent.id.to_s)
    expect(box("#label-option-#{urgent.id}")['height']).to be >= 32
  end

  describe 'the unsaved draft' do
    before do
      task.update!(chosen_labels: [study])
      visit board_path(board)
    end

    it 'keeps checked and unchecked labels after an outside click, and discards them with Cancelar' do
      open_task
      option('Urgente').click
      option('Estudio').click
      close_outside

      open_task

      expect_checked('Urgente')
      expect_checked('Estudio', checked: false)
      expect(page).to have_selector("#{dialog} .task-detail-dialog__draft", text: 'Cambios sin guardar')
      within(dialog) { click_button 'Cancelar' }

      open_task

      expect_checked('Urgente', checked: false)
      expect_checked('Estudio')
      expect(task.reload.labels).to eq([study])
    end

    it 'keeps no draft when the labels were left as they were' do
      open_task
      close_outside

      open_task

      expect(page).to have_no_selector('.task-detail-dialog__draft')
    end

    it 'keeps the labels of the creation dialog after an outside click' do
      open_creation('Nueva')
      option('Urgente').click
      close_outside

      open_creation('')

      expect_checked('Urgente')
      expect_checked('Estudio', checked: false)
    end
  end

  it 'puts the labels on the list row, between the name and the date' do
    task.update!(due_on: Date.new(2099, 12, 22), chosen_labels: [urgent, study])
    plain = create(:task, column: todo, name: 'Sin fecha', chosen_labels: [urgent])
    visit board_path(board)
    switch_to_list

    row = ".task-card[data-id='#{task.id}']"
    name, labels, due, actions, card_box =
      %w[.task-card__name .task-card__labels .task-card__due .task-card__actions].map { |part| box("#{row} #{part}") } +
      [box(row)]
    expect(labels['left']).to be >= name['right']
    expect(due['left']).to be >= labels['right']
    expect(due['right']).to be <= actions['left']
    expect(card_box['height']).to be <= 50
    expect(box(".task-card[data-id='#{plain.id}'] .task-card__labels")['left']).to eq(labels['left'])
  end

  it 'keeps the name readable on a narrow list row' do
    task.update!(due_on: Date.new(2099, 12, 22), chosen_labels: [urgent, study])
    page.driver.browser.manage.window.resize_to(600, 900)
    visit board_path(board)
    switch_to_list

    row = ".task-card[data-id='#{task.id}']"
    name = box("#{row} .task-card__name")
    labels = box("#{row} .task-card__labels")
    expect(name['width']).to be >= 80
    expect(labels['top']).to be >= name['bottom']
    expect(labels['right']).to be <= box(row)['right']
  end

  it "offers only this board's labels" do
    create(:label, board: create(:board, user: user), name: 'De otro tablero')
    visit board_path(board)

    open_task

    expect(page.all("#{dialog} .label-option").map(&:text)).to eq(%w[Urgente Estudio])
  end
end
