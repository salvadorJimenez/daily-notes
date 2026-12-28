# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B7 (spec S7: two board views with a switcher, remembered per
# user; drag and drop works in both; mockup
# design/boards-redesign/03-lista-agrupada.html). The list view is the same
# markup and controllers as the cards view under different CSS, so these specs
# assert computed layout and that each interaction still works in it.
RSpec.describe 'Board View grouped list and view switcher (B7)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task_a) { create(:task, column: todo, name: 'A', description: 'Primera') }
  let!(:task_b) { create(:task, column: todo, name: 'B', description: 'Segunda') }
  let!(:task_z) { create(:task, column: in_progress, name: 'Z') }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  def view_radio(label)
    find('.view-switcher__option', text: label).find('input', visible: :all)
  end

  def switch_to(label)
    find('.view-switcher__option', text: label).click
  end

  def expect_view(view)
    expect(page).to have_selector(".board-view[data-view='#{view}']")
  end

  def expect_stored(view)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    sleep 0.02 until user.reload.board_view == view || deadline_passed?(deadline)
    expect(user.board_view).to eq(view)
  end

  def rect(selector)
    page.evaluate_script(<<~JS, selector)
      (() => {
        const r = document.querySelector(arguments[0]).getBoundingClientRect();
        return { left: r.left, top: r.top, width: r.width, height: r.height, right: r.right, bottom: r.bottom };
      })()
    JS
  end

  def style_of(selector, property, pseudo = nil)
    page.evaluate_script('getComputedStyle(document.querySelector(arguments[0]), arguments[2])[arguments[1]]',
                         selector, property, pseudo)
  end

  def column_selector(column) = ".column[data-id='#{column.id}']"
  def card_selector(task) = ".task-card[data-id='#{task.id}']"
  def card(task) = find(card_selector(task))

  def column_ids
    page.all('.column[data-id]').map { |el| el['data-id'].to_i }
  end

  def task_ids_in(column)
    page.all("#column-#{column.id}-tasks .task-card[data-id]").map { |el| el['data-id'].to_i }
  end

  def expect_count(column, count)
    expect(page).to have_selector("#column-#{column.id}-count", text: /\A#{count}\z/)
  end

  def seeded_column_rects
    [todo, in_progress, done].map { |column| rect(column_selector(column)) }
  end

  def expect_stacked_sections
    sections = seeded_column_rects
    expect(sections.pluck('left').uniq.size).to eq(1)
    expect(sections.pluck('width')).to all(be_between(600, 980))
    expect_no_vertical_overlap(sections)
  end

  def expect_no_vertical_overlap(sections)
    sections.each_cons(2) { |above, below| expect(below['top']).to be >= above['bottom'] }
  end

  def expect_side_by_side_columns
    columns = seeded_column_rects
    expect(columns.pluck('top').uniq.size).to eq(1)
    columns.each_cons(2) { |left, right| expect(right['left']).to be >= left['right'] }
  end

  describe 'the switcher' do
    before { visit board_path(board) }

    it 'is a named radio group in the board header with "Tarjetas" chosen by default' do
      group = find('.board-view__header [role="radiogroup"][aria-label="Vista del tablero"]')

      expect(group.all('.view-switcher__option').map(&:text)).to eq(%w[Tarjetas Lista])
      expect(view_radio('Tarjetas')).to be_checked
      expect(view_radio('Lista')).not_to be_checked
      expect_view('cards')
      expect_side_by_side_columns
    end

    it 'switches immediately without a reload, stores the choice and switches back' do
      page.execute_script('window.__sameDocument = true')

      switch_to('Lista')

      expect_view('list')
      expect(view_radio('Lista')).to be_checked
      expect_stacked_sections
      expect_stored('list')

      switch_to('Tarjetas')

      expect_view('cards')
      expect_side_by_side_columns
      expect(style_of("#{card_selector(task_a)} .task-card__description", 'display')).not_to eq('none')
      expect_stored('cards')
      expect(page.evaluate_script('window.__sameDocument')).to be(true)
    end

    it 'is operated with the keyboard, with a visible focus ring' do
      page.execute_script("document.querySelector('.view-switcher input:checked').focus()")

      page.driver.browser.action.send_keys(:arrow_right).perform

      expect_view('list')
      expect(view_radio('Lista')).to be_checked
      expect(style_of('.view-switcher input:checked + .view-switcher__label', 'outlineStyle')).to eq('solid')
      expect_stored('list')

      page.driver.browser.action.send_keys(:arrow_left).perform

      expect_view('cards')
      expect_stored('cards')
    end

    it 'survives a reload, a new session and another board' do
      switch_to('Lista')
      expect_stored('list')

      visit board_path(board)
      expect_view('list')
      expect_stacked_sections

      Capybara.reset_sessions!
      login_as(user, password)
      visit board_path(create(:board, user: user, name: 'Casa'))

      expect_view('list')
      expect(view_radio('Lista')).to be_checked
    end

    it 'does not bring the old view back on browser Back to another board' do
      other = create(:board, user: user, name: 'Casa')
      visit board_path(board)
      click_link 'Casa'
      expect(page).to have_selector('h1', text: 'Casa')
      expect(page).to have_current_path(board_path(other))

      switch_to('Lista')
      expect_stored('list')
      page.go_back

      expect(page).to have_selector('h1', text: 'Sprint 12')
      expect_view('list')
      expect(view_radio('Lista')).to be_checked
    end
  end

  describe 'the list layout' do
    before do
      user.update!(board_view: 'list')
      visit board_path(board)
    end

    it 'stacks named and counted sections of compact rows' do
      expect_stacked_sections
      expect(find(column_selector(todo)).find('.column__name').text).to eq('To Do')
      expect_count(todo, 2)

      header = "#{column_selector(todo)} .column__header"
      name = rect("#{header} .column__name")
      count = rect("#{header} .column__count")
      expect(count['left'] - name['right']).to be_between(0, 16)

      row = rect(card_selector(task_a))
      expect(row['width']).to eq(rect(column_selector(todo))['width'])
      expect(row['height']).to be <= 48
      expect(rect(card_selector(task_b))['top']).to be >= row['bottom']
      expect(style_of("#{card_selector(task_a)} .task-card__description", 'display')).to eq('none')
      expect(style_of("#column-#{done.id}-tasks", 'content', '::after')).to eq('none')
    end

    it 'keeps rows inside the board on a narrow window, wrapping long names' do
      task = create(:task, column: todo, name: 'Ordenar apuntes de Rails 8 y revisar la guía de migraciones')
      page.driver.browser.manage.window.resize_to(600, 900)
      visit board_path(board)

      overflow = page.evaluate_script(
        "(() => { const el = document.querySelector('.board-view'); return el.scrollWidth - el.clientWidth })()"
      )
      expect(overflow).to eq(0)
      row = rect(card_selector(task))
      expect(row['height']).to be > rect(card_selector(task_a))['height']
      expect(rect("#{card_selector(task)} .task-card__name")['right']).to be <= row['right']
      expect(rect('.view-switcher')['right']).to be <= page.evaluate_script('window.innerWidth')
    ensure
      page.driver.browser.manage.window.resize_to(1400, 900)
    end
  end

  describe 'interactions in the list view' do
    before do
      user.update!(board_view: 'list')
      visit board_path(board)
    end

    it 'reorders within a section by dragging the whole row, with a row placeholder and preview' do
      begin_native_drag(card(task_b).native)

      ghost = '.task-card.sortable-ghost'
      expect(page).to have_selector(ghost)
      expect(style_of(ghost, 'borderTopStyle')).to eq('dashed')
      expect(rect(ghost)['height']).to be <= 50
      # The preview is tilted, so its layout box is measured, not its rect.
      expect(find('.sortable-drag-preview', visible: :all)['offsetHeight'].to_i).to be <= 50

      complete_native_drag(card(task_a).native)

      expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])
      expect(page).to have_no_selector('dialog[open]')
      visit board_path(board)
      expect(task_ids_in(todo)).to eq([task_b.id, task_a.id])
    end

    it 'moves a row across sections, updating counts and the Done muting' do
      task_d = create(:task, column: done, name: 'D')
      visit board_path(board)

      native_drag(card(task_b).native, card(task_d).native)

      expect(task_ids_in(done)).to contain_exactly(task_b.id, task_d.id)
      expect_count(todo, 1)
      expect_count(done, 2)
      expect(card(task_b)['data-muted']).to eq('true')
      expect(style_of(card_selector(task_b), 'opacity')).to eq('0.85')
      expect(task_b.reload.column).to eq(done)
    end

    it 'shows the empty-section drop area only while dragging and accepts the drop' do
      empty = "#column-#{done.id}-tasks"
      expect(style_of(empty, 'content', '::after')).to eq('none')

      begin_native_drag(card(task_b).native)

      expect(style_of(empty, 'content', '::after')).to eq('"Arrastra una tarjeta aquí"')
      expect(rect(empty)['height']).to be_between(40, 60)

      complete_native_drag(find(empty).native)

      expect(task_ids_in(done)).to eq([task_b.id])
      expect(task_b.reload.column).to eq(done)
      expect(style_of(empty, 'content', '::after')).to eq('none')
    end

    it 'reorders sections by their handle' do
      native_drag(find("#{column_selector(done)} .block-row__handle").native, find(column_selector(todo)).native)

      expect(column_ids).to eq([done.id, todo.id, in_progress.id])
      visit board_path(board)
      expect(column_ids).to eq([done.id, todo.id, in_progress.id])
    end

    it 'opens the detail with a click anywhere on the row, and with Enter on its name' do
      card(task_a).click
      expect(page).to have_selector('dialog.task-detail-dialog[open]')
      expect(page).to have_field('task[name]', with: 'A')

      visit board_path(board)
      card(task_b).find('.task-card__name').send_keys(:enter)

      expect(page).to have_selector('dialog.task-detail-dialog[open]')
      expect(page).to have_field('task[name]', with: 'B')
    end

    it 'renames a card and a section from their context menus' do
      row = card(task_a)
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Renombrar').click
      row.find('.inline-form__input').set("A renombrada\n")

      expect(page).to have_selector('.task-card__name', text: 'A renombrada')
      expect(task_a.reload.name).to eq('A renombrada')

      header = find("#{column_selector(done)} .column__header")
      header.hover
      header.find('.context-menu__trigger').click
      header.find('.context-menu__option', text: 'Renombrar').click
      find("#{column_selector(done)} .column__inline-form .inline-form__input").set("Hecho\n")

      expect(page).to have_selector('.column__name', text: 'Hecho')
      expect(done.reload.name).to eq('Hecho')
      expect_view('list')
    end

    it 'updates and deletes a card from the detail without a reload' do
      card(task_a).click
      within('dialog.task-detail-dialog[open]') do
        fill_in 'Nombre', with: 'A movida'
        select 'Done', from: 'Columna'
        click_button 'Guardar'
      end

      expect(page).to have_selector("#column-#{done.id}-tasks .task-card__name", text: 'A movida')
      expect(rect(card_selector(task_a))['height']).to be <= 48

      row = card(task_b)
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Eliminar').click
      within('dialog.delete-dialog[open]') { click_button 'Eliminar' }

      expect(page).to have_no_selector(card_selector(task_b))
      expect(Task.exists?(task_b.id)).to be(false)
      expect_view('list')
    end

    it 'adds cards from the composer, which closes on focus loss keeping the draft' do
      area = "#add-task-#{done.id}"
      find("#{area} .add-task__trigger").click
      find("#{area} .composer__field").send_keys('Nueva', :enter)

      expect(page).to have_selector("#column-#{done.id}-tasks .task-card__name", text: 'Nueva')
      expect_count(done, 1)
      expect(page).to have_selector("#{area} .composer__field:focus")

      find("#{area} .composer__field").send_keys('Borrador')
      find('h1').click

      expect(page).to have_no_selector("#{area} .composer__field")
      find("#{area} .add-task__trigger").click
      expect(find("#{area} .composer__field").value).to eq('Borrador')

      within(area) { click_button 'Más opciones' }
      expect(page).to have_selector('#new_task_name:focus')
      within('dialog.task-detail-dialog[open]') { click_button 'Guardar' }

      expect(page).to have_selector("#column-#{done.id}-tasks .task-card__name", text: 'Borrador')
      expect_count(done, 2)
    end

    it 'adds a section from the slot at the end of the list' do
      find('#add-column-affordance .column__add-trigger').click
      find('#add-column-affordance .composer__field').send_keys('Revisión', :enter)

      expect(page).to have_selector('.column__name', text: 'Revisión')
      added = board.columns.reload.find_by!(name: 'Revisión')
      expect(rect(column_selector(added))['top']).to be >= rect(column_selector(done))['bottom']
      expect(rect(column_selector(added))['width']).to eq(rect(column_selector(done))['width'])
      expect(rect('#add-column-affordance')['top']).to be >= rect(column_selector(added))['bottom']
    end
  end
end
