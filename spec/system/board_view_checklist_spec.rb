# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B6, specs S4 (checklist with progress) and S7 (both views).
RSpec.describe 'Board View checklist (B6)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task) { create(:task, column: todo, name: 'Revisar PR') }
  let(:dialog) { 'dialog.task-detail-dialog[open]' }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
    visit board_path(board)
  end

  def items(*texts, done: [])
    texts.map { |text| create(:checklist_item, task: task, text: text, done: done.include?(text)) }
  end

  def stored = task.checklist_items.reload.map { |item| [item.text, item.done] }

  def open_task(name = 'Revisar PR')
    find('.task-card__name', text: name).click
    expect(page).to have_selector(dialog)
    expect(page).to have_selector("#{dialog} .checklist__new")
  end

  def open_creation(name)
    find("#add-task-#{todo.id} .add-task__trigger").click
    find("#add-task-#{todo.id} .composer__field").send_keys(name)
    within("#add-task-#{todo.id}") { click_button 'Más opciones' }
    wait_for_creation_dialog
  end

  # Turbo focuses the autofocus field again as it finishes the frame: typing
  # elsewhere before that would end up in the name.
  def wait_for_creation_dialog
    expect(page).to have_selector('turbo-frame#task-detail-dialog[complete]')
    expect(page).to have_selector('#new_task_name:focus')
  end

  def new_field = find("#{dialog} .checklist__new")
  def texts = all("#{dialog} .checklist__item .checklist__text").map(&:value)
  def rows = all("#{dialog} .checklist__item")
  def row(index) = rows[index]
  def check(index) = row(index).find('.checklist__check').click

  def expect_texts(*expected)
    expect(page).to have_selector("#{dialog} .checklist__item", count: expected.size)
    expect(texts).to eq(expected)
  end

  def expect_dialog_progress(text, width)
    expect(page).to have_selector("#{dialog} .checklist__count", text: text, exact_text: true)
    fill = find("#{dialog} .checklist__fill", visible: :all)
    expect(fill['style']).to include("width: #{width}%")
  end

  def expect_card_progress(text, record: task)
    selector = ".task-card[data-id='#{record.id}'] .task-card__checklist-count"
    return expect(page).to have_no_selector(selector) unless text

    expect(page).to have_selector(selector, text: text, exact_text: true)
  end

  def save
    within(dialog) { click_button 'Guardar' }
    expect(page).to have_no_selector('dialog[open]')
  end

  def close_outside
    page.driver.browser.action.move_to_location(5, 5).click.perform
    expect(page).to have_no_selector('dialog[open]')
  end

  def mark_page = page.execute_script('window.notReloaded = true')
  def expect_not_reloaded = expect(page.evaluate_script('window.notReloaded')).to be(true)

  it 'adds with Enter without submitting, checks with a live count, and saves it all with Guardar' do
    mark_page
    open_task
    expect(page).to have_no_selector("#{dialog} .checklist__count")

    new_field.send_keys('Leer la intro', :enter, '   ', :enter)
    new_field.set('')
    new_field.send_keys('Instalar', :enter, 'Probar', :enter)

    expect_texts('Leer la intro', 'Instalar', 'Probar')
    expect(page).to have_selector("#{dialog} .checklist__new:focus")
    expect_dialog_progress('0/3', 0)

    check(0)
    expect_dialog_progress('1/3', 33)
    expect(stored).to be_empty

    save

    expect_card_progress('1/3')
    expect(stored).to eq([['Leer la intro', true], ['Instalar', false], ['Probar', false]])
    expect_not_reloaded
  end

  it 'saves a text still in the new field, and adds with its button' do
    open_task
    new_field.set('Uno')
    within(dialog) { click_button 'Agregar' }
    expect_texts('Uno')
    new_field.set('Dos')

    save

    expect(stored).to eq([['Uno', false], ['Dos', false]])
    expect_card_progress('0/2')
  end

  it 'renames, unchecks and removes, keeping Enter in a row from saving' do
    items('Uno', 'Dos', 'Tres', done: ['Uno'])
    visit board_path(board)
    open_task
    expect_dialog_progress('1/3', 33)

    row(1).find('.checklist__text').set('Segundo')
    row(1).find('.checklist__text').send_keys(:enter)
    expect(page).to have_selector("#{dialog} .checklist__new:focus")
    check(0)
    row(2).find('.checklist__remove').click

    expect_texts('Uno', 'Segundo')
    expect_dialog_progress('0/2', 0)
    expect(stored).to eq([['Uno', true], ['Dos', false], ['Tres', false]])

    save

    expect(stored).to eq([['Uno', false], ['Segundo', false]])
    expect_card_progress('0/2')
  end

  it 'discards every change with Cancelar' do
    items('Uno', done: ['Uno'])
    visit board_path(board)
    open_task
    new_field.send_keys('Dos', :enter)
    row(0).find('.checklist__remove').click

    within(dialog) { click_button 'Cancelar' }
    expect(page).to have_no_selector('dialog[open]')

    open_task
    expect_texts('Uno')
    expect(page).to have_no_selector('.task-detail-dialog__draft')
    expect(stored).to eq([['Uno', true]])
  end

  it 'keeps the checklist in the unsaved draft' do
    items('Uno', 'Dos')
    visit board_path(board)
    open_task
    row(0).find('.checklist__text').set('Primero')
    check(0)
    row(1).find('.checklist__remove').click
    new_field.send_keys('Tres', :enter, 'A medias')

    close_outside
    open_task

    expect_texts('Primero', 'Tres')
    expect(row(0).find('.checklist__check')).to be_checked
    expect(new_field.value).to eq('A medias')
    expect_dialog_progress('1/2', 50)
    expect(page).to have_selector("#{dialog} .task-detail-dialog__draft", text: 'Cambios sin guardar')
    expect(stored).to eq([['Uno', false], ['Dos', false]])

    save

    expect(stored).to eq([['Primero', true], ['Tres', false], ['A medias', false]])
  end

  it 'gives no draft notice when nothing changed' do
    items('Uno')
    visit board_path(board)
    open_task
    close_outside

    open_task

    expect_texts('Uno')
    expect(page).to have_no_selector('.task-detail-dialog__draft')
  end

  it 'creates a task with its checklist, keeping the draft of the creation dialog' do
    open_creation('Con pasos')
    new_field.send_keys('Uno', :enter, 'Dos', :enter)
    check(1)
    close_outside

    open_creation('Con pasos')
    expect_texts('Uno', 'Dos')
    expect_dialog_progress('1/2', 50)
    save

    created = todo.tasks.find_by!(name: 'Con pasos')
    expect(created.checklist_items.map { |item| [item.text, item.done] }).to eq([['Uno', false], ['Dos', true]])
    expect_card_progress('1/2', record: created)
  end

  it 'is operable with the keyboard and labelled' do
    items('Uno', 'Dos')
    visit board_path(board)
    open_task
    expect(new_field['aria-label']).to eq('Nuevo elemento del checklist')
    expect(row(0).find('.checklist__remove')['aria-label']).to eq('Quitar «Uno»')
    expect(row(0).find('.checklist__text')['aria-label']).to eq('Texto del elemento')

    box = row(0).find('.checklist__check')
    expect(box['aria-label']).to eq('Uno')
    box.send_keys(:enter)
    box.send_keys(:space)
    expect(page).to have_selector(dialog)
    expect_dialog_progress('1/2', 50)

    row(0).find('.checklist__remove').send_keys(:enter)

    expect_texts('Dos')
    expect(page).to have_selector("#{dialog} .checklist__remove:focus")
  end

  it 'stops adding at 50 items' do
    items(*Array.new(49) { |i| "n#{i}" })
    visit board_path(board)
    open_task

    new_field.send_keys('última', :enter)

    expect(page).to have_selector("#{dialog} .checklist__item", count: 50)
    expect(page).to have_selector("#{dialog} .checklist__new:disabled")
    expect(page).to have_selector("#{dialog} .checklist__limit", text: 'Máximo 50 elementos.')

    row(0).find('.checklist__remove').click
    expect(page).to have_selector("#{dialog} .checklist__new:enabled")
  end

  %w[cards list].each do |view|
    describe "in the #{view} view" do
      let!(:plain) { create(:task, column: todo, name: 'Sin lista') }

      before do
        items('Uno', 'Dos', done: ['Uno'])
        visit board_path(board)
        if view == 'list'
          find('.view-switcher__option', text: 'Lista').click
          expect(page).to have_selector(".board-view[data-view='list']")
        end
      end

      it 'shows the progress, updated and highlighted when complete after a save' do
        expect_card_progress('1/2')
        expect_card_progress(nil, record: plain)
        bar = ".task-card[data-id='#{task.id}'] .task-card__progress"
        expect(page).to have_selector(bar, visible: view == 'cards' ? :visible : :hidden)
        expect(page).to have_no_selector('.task-card__checklist--complete')

        mark_page
        open_task
        check(1)
        save

        expect_card_progress('2/2')
        expect(page).to have_selector(".task-card[data-id='#{task.id}'] .task-card__checklist--complete")
        expect_not_reloaded
      end
    end
  end
end
