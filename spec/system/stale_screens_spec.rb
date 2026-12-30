# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md, G1, G2, H1, H2 and H5: the screen after a
# delete, a rename, a settings change or a refused drag says what the server
# holds, and nothing being typed is lost. Real browser: snapshots, streams and
# drags only exist in a rendered page.
RSpec.describe 'Screens after a delete, a rename, a setting or a refused drag', type: :system do
  include NoteDraftHelpers
  include HeldRequestHelpers

  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan') }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task) { create(:task, column: todo, name: 'A') }
  let!(:other) { create(:task, column: todo, name: 'B') }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  def sidebar_row(record)
    selector = "##{ActionView::RecordIdentifier.dom_id(record)}"
    record.is_a?(Folder) ? "#{selector} > .folder__row" : selector
  end

  def delete_from_sidebar(record)
    row = sidebar_row(record)
    find(row).hover
    find("#{row} .context-menu__trigger").click
    find("#{row} .context-menu__option", text: 'Eliminar').click
    within('dialog.delete-dialog[open]') { click_button 'Eliminar' }
    expect(page).to have_no_css('dialog[open]')
  end

  def rename(record, name)
    id = "##{ActionView::RecordIdentifier.dom_id(record)}"
    open_rename(id)
    form = record.is_a?(Folder) ? "#{id} > .folder__inline-form" : id
    find("#{form} .inline-form__input").set(name).then { find("#{form} .inline-form__input").send_keys(:enter) }
    wait_until("#{name} stored") { record.reload.then { |saved| saved.try(:title) || saved.name } == name }
  end

  def expect_empty_panel
    expect(page).to have_css('.main-panel__empty', text: 'Selecciona una nota o un tablero')
    expect(page).to have_no_css('.note-editor, .board-view')
    expect(page).to have_current_path(root_path)
    expect(page).to have_title('Daily Todo List')
  end

  def open_folder(record = folder)
    row = find("##{ActionView::RecordIdentifier.dom_id(record)}")
    row.find('.folder__header').click if row[:class].include?('collapsed')
  end

  def open_board_link(record = board)
    within('#board-list') { click_link record.name }
    expect(page).to have_css('.board-view__title', text: record.name)
  end

  def open_note_link(record)
    open_folder(record.folder)
    follow_note_link(record)
  end

  describe 'deleting what is open (G1)' do
    let!(:other_folder) { create(:folder, user: user, name: 'Casa') }
    let!(:other_board) { create(:board, user: user, name: 'Compras') }

    it 'empties the panel when the folder of the open note is deleted' do
      visit note_path(note)

      delete_from_sidebar(folder)

      expect_empty_panel
      expect(page).to have_no_css('#folder-list', text: 'Trabajo')
    end

    it 'empties the panel when the open board is deleted' do
      visit board_path(board)

      delete_from_sidebar(board)

      expect_empty_panel
      expect(page).to have_no_css('#board-list', text: 'Sprint 12')
    end

    it 'empties it with a column rename left half typed on the board' do
      visit board_path(board)
      open_rename("#column_#{todo.id}")
      find("#column_#{todo.id} > .column__inline-form .inline-form__input").set('A medias')

      delete_from_sidebar(board)

      expect_empty_panel
    end

    it 'leaves the open note alone when another folder or a board is deleted' do
      visit note_path(note)
      editor.click

      delete_from_sidebar(other_folder)
      delete_from_sidebar(other_board)

      expect(page).to have_css('h1.note-editor__title', text: 'Plan')
      expect(page).to have_current_path(note_path(note))
      expect(page).to have_no_css('.main-panel__empty')
    end

    it 'leaves the open board alone when another board or a folder is deleted' do
      visit board_path(board)

      delete_from_sidebar(other_board)
      delete_from_sidebar(other_folder)

      expect(page).to have_css('.board-view__title', text: 'Sprint 12')
      expect(page).to have_current_path(board_path(board))
      expect(page).to have_no_css('.main-panel__empty')
    end
  end

  describe 'saving settings and the board view (G2)' do
    # The first save waits for `release_requests`; every answer is counted.
    let(:hold_first_js) { <<~JS }
      const real = window.fetch
      window.__sent = 0
      window.__done = 0
      const gate = new Promise((resolve) => { window.__release = resolve })
      window.fetch = async (input, options) => {
        if (!String(input.url || input).endsWith('/preference')) return real(input, options)
        if (++window.__sent === 1) await gate
        const response = await real(input, options)
        window.__done += 1
        return response
      }
    JS

    def hold_first_save
      page.execute_script(hold_first_js)
    end

    def answer_saves_with(script)
      page.execute_script(<<~JS)
        window.__fetch ||= window.fetch
        window.fetch = (input, options) => {
          if (!String(input.url || input).endsWith('/preference')) return window.__fetch(input, options)
          #{script}
        }
      JS
    end

    def go_offline
      answer_saves_with("return Promise.reject(new TypeError('Failed to fetch'))")
    end

    def mend_network
      page.execute_script('window.fetch = window.__fetch')
    end

    def choose_view(label)
      find('.view-switcher__option', text: label).click
    end

    def open_note_settings
      find('.sidebar-settings__trigger').click
      find('.settings-dialog [role="tab"]', text: 'Notas').click
    end

    def pick(id)
      choose(id, allow_label_click: true)
    end

    def expect_view(view)
      expect(page).to have_css(".board-view[data-view='#{view}']")
      expect(page).to have_css(".view-switcher input[value='#{view}']:checked", visible: :all)
    end

    def expect_stored(column, value)
      wait_until("#{column} = #{value}") { user.reload.public_send(column) == value }
    end

    def expect_notice(text)
      expect(page).to have_css('.unsaved-notices p span', exact_text: text)
    end

    let(:view_failed) { 'No se pudo guardar la vista del tablero.' }
    let(:offline) { 'Sin conexión. Inténtalo de nuevo cuando vuelva.' }

    it 'saves two quick view changes in order' do
      visit board_path(board)
      hold_first_save

      choose_view('Lista')
      choose_view('Tarjetas')
      sleep 0.3
      release_requests
      wait_until('both saves answered') { page.evaluate_script('window.__done') == 2 }

      expect(user.reload.board_view).to eq('cards')
      expect_view('cards')
      expect(page).to have_no_css('.unsaved-notices')
    end

    it 'saves two quick font changes in order' do
      visit board_path(board)
      open_note_settings
      hold_first_save

      pick('note_font_serif')
      pick('note_font_mono')
      sleep 0.3
      release_requests
      wait_until('both saves answered') { page.evaluate_script('window.__done') == 2 }

      expect(user.reload.note_font).to eq('mono')
      expect(page).to have_css("html[data-note-font='mono']")
    end

    it 'shows the chosen view on a board opened before the save is answered' do
      create(:board, user: user, name: 'Compras')
      visit board_path(board)
      hold_first_save
      choose_view('Lista')

      within('#board-list') { click_link 'Compras' }
      expect(page).to have_css('.board-view__title', text: 'Compras')

      expect_view('list')
      release_requests
      expect_stored(:board_view, 'list')
      expect_view('list')
    end

    it 'shows the stored view again, and says so, when offline; the next change saves' do
      visit board_path(board)
      go_offline

      choose_view('Lista')

      expect_notice("#{view_failed} #{offline}")
      expect_view('cards')
      expect(user.reload.board_view).to eq('cards')

      mend_network
      choose_view('Lista')
      expect_stored(:board_view, 'list')
      expect(page).to have_no_css('.unsaved-notices')
      expect_view('list')
    end

    it 'shows the stored font again, and says so inside the settings dialog' do
      visit board_path(board)
      open_note_settings
      go_offline

      pick('note_font_serif')

      expect(page).to have_css('dialog.settings-dialog[open] .unsaved-notices',
                               text: "No se pudo guardar el ajuste «Tipografía». #{offline}")
      expect(page).to have_css("html[data-note-font='sans']")
      expect(page).to have_checked_field('note_font_sans', visible: :all)
      within('.unsaved-notices') { click_button 'Entendido' }
      expect(page).to have_no_css('.unsaved-notices')
    end

    it 'says so after a server error' do
      visit board_path(board)
      answer_saves_with('return Promise.resolve(new Response(null, { status: 500 }))')

      choose_view('Lista')

      expect_notice("#{view_failed} Inténtalo de nuevo.")
      expect_view('cards')
    end

    it 'asks to sign in again when the session ended' do
      visit board_path(board)
      page.driver.browser.manage.delete_all_cookies

      choose_view('Lista')

      expect_notice("#{view_failed} Tu sesión terminó: inicia sesión de nuevo en otra pestaña y vuelve a intentarlo.")
      expect(page).to have_link('inicia sesión de nuevo')
      expect_view('cards')
    end

    it 'keeps only the latest choice when an older save fails' do
      visit board_path(board)
      open_note_settings
      page.execute_script(<<~JS)
        const real = window.fetch
        let fail
        window.__release = () => fail()
        let first = true
        window.fetch = (input, options) => {
          if (!first || !String(input.url || input).endsWith('/preference')) return real(input, options)
          first = false
          return new Promise((_resolve, reject) => { fail = () => reject(new TypeError('Failed to fetch')) })
        }
      JS

      pick('note_font_serif')
      pick('note_font_mono')
      release_requests

      expect_stored(:note_font, 'mono')
      expect(page).to have_css("html[data-note-font='mono']")
      expect(page).to have_no_css('.unsaved-notices')
    end
  end

  describe 'Back and Forward after a rename (H1)' do
    let!(:second) { create(:note, folder: folder, title: 'Ideas') }

    it 'show a note renamed from the sidebar by its new name' do
      visit note_path(note)
      open_board_link
      open_folder

      rename(note, 'Plan nuevo')
      page.go_back

      expect(page).to have_css('h1.note-editor__title', text: 'Plan nuevo')
      expect(page).to have_css("#note-link-#{note.id}", text: 'Plan nuevo')
      page.go_forward
      expect(page).to have_css('.board-view__title', text: 'Sprint 12')
      expect(page).to have_css("#note-link-#{note.id}", text: 'Plan nuevo', visible: :all)
    end

    it 'show a note renamed in its title field by its new name' do
      visit note_path(note)
      open_note_link(second)

      find('h1.note-editor__title').click
      find('.note-editor__title-input').set('Ideas nuevas').then { editor.click }
      expect(page).to have_css("#note-link-#{second.id}", text: 'Ideas nuevas')
      page.go_back

      expect(page).to have_css('h1.note-editor__title', text: 'Plan')
      expect(page).to have_css("#note-link-#{second.id}", text: 'Ideas nuevas')
    end

    it 'show a renamed folder and board by their new names' do
      visit board_path(board)
      open_note_link(note)

      rename(folder, 'Oficina')
      rename(board, 'Sprint 13')
      page.go_back

      expect(page).to have_css('.board-view__title', text: 'Sprint 13')
      expect(page).to have_title('Sprint 13')
      expect(page).to have_css('#board-list', text: 'Sprint 13')
      expect(page).to have_css('#folder-list', text: 'Oficina')
      page.go_forward
      expect(page).to have_css('.note-editor__breadcrumb', text: 'Oficina')
    end

    it 'keep a card name left half typed in a composer' do
      visit board_path(board)
      open_card_composer(todo).send_keys('Borrador')
      open_note_link(note)

      rename(note, 'Plan nuevo')
      page.go_back

      expect(page).to have_css('.board-view__title', text: 'Sprint 12')
      expect(page).to have_css("#note-link-#{note.id}", text: 'Plan nuevo', visible: :all)
      expect(open_card_composer(todo).value).to eq('Borrador')
    end
  end

  describe 'a composer draft given back by Back' do
    it 'does not return after it was sent, when the column is dragged' do
      visit board_path(board)
      open_card_composer(todo).send_keys('Borrador')
      open_note_link(note)
      page.go_back
      expect(page).to have_css('.board-view__title', text: 'Sprint 12')
      open_card_composer(todo).send_keys(:enter)
      expect(page).to have_css('.task-card__name', text: 'Borrador')

      native_drag(find("#column_#{todo.id} .block-row__handle").native, find("#column_#{done.id}").native)

      expect(find("#add-task-#{todo.id} .composer__field", visible: :all).value).to eq('')
    end
  end

  describe 'renaming what is open (H2)' do
    it 'updates the breadcrumb of the open folder' do
      visit note_path(note)

      rename(folder, 'Oficina <b>2</b>')

      expect(page).to have_css('.note-editor__breadcrumb', exact_text: 'Oficina <b>2</b>')
      expect(page).to have_title('Plan')
    end

    it 'updates the heading and the tab title of the open board' do
      visit board_path(board)

      rename(board, 'Sprint <13> & más')

      expect(page).to have_css('.board-view__title', exact_text: 'Sprint <13> & más')
      expect(page).to have_title('Sprint <13> & más')
    end

    # Turbo keeps the <title> element between two pages with the same title.
    it 'updates the tab title of a board opened from one with the same name' do
      twin = create(:board, user: user, name: 'Sprint 12')
      visit board_path(board)
      find("##{ActionView::RecordIdentifier.dom_id(twin)} .note__link").click
      expect(page).to have_current_path(board_path(twin))

      rename(twin, 'Sprint 13')

      expect(page).to have_title('Sprint 13')
    end

    it 'leaves the open page alone when another folder or board is renamed' do
      other_board = create(:board, user: user, name: 'Compras')
      other_folder = create(:folder, user: user, name: 'Casa')
      visit board_path(board)
      rename(other_board, 'Súper')
      rename(other_folder, 'Hogar')

      expect(page).to have_css('.board-view__title', exact_text: 'Sprint 12')
      expect(page).to have_title('Sprint 12')

      open_note_link(note)
      rename(other_folder, 'Patio')
      expect(page).to have_css('.note-editor__breadcrumb', exact_text: 'Trabajo')
    end
  end

  describe 'a drag refused because the board changed elsewhere (H5)' do
    let(:changed) { 'El tablero cambió en otro lugar y se volvió a cargar.' }

    before { visit board_path(board) }

    def card_ids(column)
      all("#column-#{column.id}-tasks .task-card[data-id]").map { |card| card['data-id'].to_i }
    end

    def drag_card(record, before:)
      native_drag(find("#task_#{record.id}").native, find("#task_#{before.id}").native)
    end

    def drag_column(column, before:)
      native_drag(find("#column_#{column.id} .block-row__handle").native, find("#column_#{before.id}").native)
    end

    def column_ids
      all('.board-view__columns-list > .column[data-id]').map { |column| column['data-id'].to_i }
    end

    def expect_reloaded
      expect(page).to have_css('.sortable-error', text: changed)
    end

    def card_rename(record)
      find("#task_#{record.id} .inline-form__input")
    end

    it 'shows the cards added, renamed and removed elsewhere, and the next drag works' do
      added = create(:task, column: todo, name: 'Nueva')
      other.update!(name: 'B renombrada')
      moved = create(:task, column: done, name: 'Lista')

      drag_card(other, before: task)

      expect_reloaded
      expect(card_ids(todo)).to eq([task.id, other.id, added.id])
      expect(card_ids(done)).to eq([moved.id])
      expect(page).to have_css("#task_#{other.id} .task-card__name", text: 'B renombrada')
      expect(page).to have_css("#column-#{todo.id}-count", text: '3')

      drag_card(added, before: task)

      expect(page).to have_no_css('.sortable-error', visible: :visible)
      expect(todo.tasks.order(:position).pluck(:id)).to eq([added.id, task.id, other.id])
    end

    it 'keeps a composer and a card rename that are half typed' do
      open_card_composer(in_progress).send_keys('Tarjeta a medias')
      open_rename("#task_#{task.id}")
      card_rename(task).set('A medias')
      added = create(:task, column: todo, name: 'Nueva')
      task.update!(description: 'cambiada')

      drag_card(other, before: task)

      expect_reloaded
      expect(page).to have_css("#task_#{added.id}")
      expect(card_rename(task).value).to eq('A medias')
      # Closed when the rename took the focus; its text is still there.
      expect(open_card_composer(in_progress).value).to eq('Tarjeta a medias')
    end

    it 'keeps a half typed rename of a card deleted elsewhere, and says it is gone' do
      open_rename("#task_#{task.id}")
      card_rename(task).set('A medias')
      task.destroy!
      third = create(:task, column: todo, name: 'C')

      drag_card(other, before: task)

      expect_reloaded
      expect(card_rename(task).value).to eq('A medias')
      expect(page).to have_css("#task_#{task.id} .inline-form__error", text: 'Ya no existe')

      drag_card(third, before: other)

      expect(page).to have_no_css('.sortable-error', visible: :visible)
      wait_until('order stored') { todo.tasks.order(:position).pluck(:id) == [third.id, other.id] }
    end

    it 'keeps a half typed card of a column deleted elsewhere, and reorders the others' do
      open_card_composer(in_progress).send_keys('Tarjeta a medias')
      in_progress.destroy!
      added = create(:column, board: board, name: 'QA')

      drag_column(done, before: todo)

      expect_reloaded
      expect(column_ids).to eq([todo.id, done.id, added.id])
      expect(find("#add-task-#{in_progress.id} .composer__field").value).to eq('Tarjeta a medias')
      expect(page).to have_css("#add-task-#{in_progress.id} .composer__error", text: 'Ya no existe')

      drag_column(added, before: todo)

      wait_until('order stored') { board.columns.reload.map(&:id) == [added.id, todo.id, done.id] }
    end

    it 'drops the columns deleted elsewhere that hold nothing typed, and renames the others' do
      in_progress.destroy!
      todo.update!(name: 'Pendientes')

      drag_column(done, before: todo)

      expect_reloaded
      expect(page).to have_no_css("#column_#{in_progress.id}")
      expect(page).to have_css("#column_#{todo.id} .column__name", text: 'Pendientes')
      expect(column_ids).to eq([todo.id, done.id])
    end
  end
end
