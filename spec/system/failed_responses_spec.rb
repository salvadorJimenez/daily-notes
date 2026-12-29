# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md, C1, C2, D1, D2 and H4: no failed or redirected
# response discards typed text or closes what holds it. Real browser: what Turbo
# does with such a response only exists in a rendered page.
RSpec.describe 'Failed and redirected saves keep the typed text', type: :system do
  include NoteDraftHelpers
  include FailedSaveSurfaces

  let(:typed) { FailedSaveSurfaces::TYPED }
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan') }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:task) { create(:task, column: todo, name: 'Revisar PR') }
  let(:dialog) { 'dialog.task-detail-dialog[open]' }
  let(:signed_out_message) do
    'Tu sesión terminó. El texto sigue aquí: inicia sesión de nuevo en otra pestaña y vuelve a intentarlo.'
  end

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  def open_new_row(add_label)
    visit board_path(board)
    find("button[aria-label='#{add_label}']").click
  end

  def open_rename(path, row)
    visit path
    # A folder's or column's own row, not the ones of what it holds.
    menu_owner = row.start_with?('#folder_', '#column_') ? "#{row} > :first-child" : row
    find(menu_owner).hover
    find("#{menu_owner} .context-menu__trigger").click
    find("#{menu_owner} .context-menu__option", text: 'Renombrar').click
  end

  def resolve(value)
    value.respond_to?(:call) ? instance_exec(&value) : value
  end

  def type_in(surface)
    instance_exec(&surface.open)
    instance_exec(&surface.field).set(typed)
    @path = page.evaluate_script('window.location.pathname')
  end

  def send_text(surface)
    instance_exec(&surface.submit)
  end

  def expect_message(surface, text)
    expect(page).to have_css(resolve(surface.message), exact_text: text)
  end

  # Still where it was typed, with nothing replaced.
  def expect_kept(surface)
    expect(instance_exec(&surface.field).value).to eq(typed)
    expect(page).to have_current_path(@path)
    expect(page).to have_no_content('Content missing')
  end

  def expect_saved(surface)
    wait_until("#{surface.name} stored") { instance_exec(&surface.stored) }
    expect(page).to have_no_css(resolve(surface.message))
  end

  def expect_nothing_saved(surface)
    expect(instance_exec(&surface.stored)).to be(false)
  end

  # Every non-GET request gets `script` instead of the network.
  def break_network(script)
    page.execute_script(<<~JS)
      window.__fetch ||= window.fetch
      window.fetch = (input, options) => {
        if ((options?.method || 'GET').toUpperCase() === 'GET') return window.__fetch(input, options)
        #{script}
      }
    JS
  end

  def mend_network
    page.execute_script('window.fetch = window.__fetch')
  end

  def server_error
    "return Promise.resolve(new Response('<html><body>Error</body></html>', " \
      "{ status: 500, headers: { 'Content-Type': 'text/html' } }))"
  end

  def expire_session
    page.driver.browser.manage.delete_all_cookies
  end

  # The link opens a new tab, where the user signs in and closes it.
  def sign_in_again_in_another_tab
    original = page.current_window
    tab = window_opened_by { click_link 'inicia sesión de nuevo' }
    within_window(tab) { submit_sign_in }
    tab.close
    switch_to_window(original)
  end

  def submit_sign_in
    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'
    expect(page).to have_content('NOTAS')
  end

  def expect_signed_out_and_recovered(surface)
    send_text(surface)

    expect_message(surface, "#{surface.failed} #{signed_out_message}")
    expect_kept(surface)
    expect_nothing_saved(surface)

    sign_in_again_in_another_tab
    expect_kept(surface)
    send_text(surface)

    expect_saved(surface)
  end

  FailedSaveSurfaces::ALL.each do |surface|
    describe surface.name do
      it 'keeps the text after a server error, and saves it on retrying' do
        type_in(surface)
        break_network(server_error)
        send_text(surface)

        expect_message(surface, "#{surface.failed} Inténtalo de nuevo.")
        expect_kept(surface)

        mend_network
        send_text(surface)
        expect_saved(surface)
      end

      it 'keeps the text while offline, and saves it on retrying' do
        type_in(surface)
        break_network("return Promise.reject(new TypeError('Failed to fetch'))")
        send_text(surface)

        expect_message(surface, "#{surface.failed} Sin conexión. Inténtalo de nuevo cuando vuelva.")
        expect_kept(surface)

        mend_network
        send_text(surface)
        expect_saved(surface)
      end

      it 'keeps the text when the server redirects to the login page' do
        type_in(surface)
        expire_session

        expect_signed_out_and_recovered(surface)
      end

      # The test environment turns CSRF protection off; production has it on, and
      # there an expired session or an old token answers 422.
      context 'with CSRF protection' do
        around do |example|
          original = ActionController::Base.allow_forgery_protection
          ActionController::Base.allow_forgery_protection = true
          example.run
        ensure
          ActionController::Base.allow_forgery_protection = original
        end

        it 'keeps the text when the session expired' do
          type_in(surface)
          expire_session

          expect_signed_out_and_recovered(surface)
        end

        it 'keeps the text when the token is refused, and saves it on retrying' do
          type_in(surface)
          page.execute_script("document.querySelector('meta[name=\"csrf-token\"]').content = 'stale'")
          page.execute_script("document.querySelectorAll('input[name=authenticity_token]').forEach((i) => i.remove())")
          send_text(surface)

          expect_message(surface, "#{surface.failed} Inténtalo de nuevo.")
          expect_kept(surface)
          expect_nothing_saved(surface)

          send_text(surface)
          expect_saved(surface)
        end
      end

      if surface.gone
        it 'keeps the text and says so when what it saves to was deleted elsewhere' do
          type_in(surface)
          instance_exec(&surface.gone)
          send_text(surface)

          expect_message(surface, "#{surface.failed} Ya no existe: se borró en otro lugar. " \
                                  'Copia el texto antes de recargar la página.')
          expect_kept(surface)
        end
      end

      if surface.db_stub
        it 'keeps the text after a database failure' do
          type_in(surface)
          model, method = instance_exec(&surface.db_stub)
          allow_any_instance_of(model).to receive(method)
            .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
          send_text(surface)

          expect_message(surface, "#{surface.failed} Inténtalo de nuevo.")
          expect_kept(surface)
        end
      end
    end
  end

  describe 'a failed inline row' do
    it 'stays open when the focus leaves it, until Esc discards it' do
      visit board_path(board)
      find("button[aria-label='Nueva carpeta']").click
      break_network("return Promise.reject(new TypeError('Failed to fetch'))")
      field = find('#new-folder-form .inline-form__input')
      field.set(typed)
      field.send_keys(:enter)
      expect(page).to have_css('#new-folder-form .inline-form__error')

      find('.board-view__title').click

      expect(field.value).to eq(typed)
      field.send_keys(:escape)
      expect(page).to have_no_css('#new-folder-form .inline-form__input')
      find("button[aria-label='Nueva carpeta']").click
      expect(page).to have_no_css('#new-folder-form .inline-form__error')
    end

    it 'closes a failed rename with Esc' do
      open_rename(board_path(board), "#board_#{board.id}")
      break_network("return Promise.reject(new TypeError('Failed to fetch'))")
      field = find("#board_#{board.id} .inline-form__input")
      field.set(typed)
      field.send_keys(:enter)
      expect(page).to have_css("#board_#{board.id} .inline-form__error")

      field.send_keys(:escape)

      expect(page).to have_css("#board_#{board.id} .note__link", exact_text: 'Sprint 12')
      expect(page).to have_no_css("#board_#{board.id} .inline-form__input")
    end
  end

  describe 'a save superseded by the next one' do
    it 'reports nothing while that one is on its way' do
      open_rename(board_path(board), "#board_#{board.id}")
      # Held until Turbo cancels it.
      break_network('return new Promise((_, reject) => options.signal.addEventListener(' \
                    "'abort', () => reject(new DOMException('', 'AbortError'))))")
      field = find("#board_#{board.id} .inline-form__input")
      field.set(typed)
      field.send_keys(:enter)
      field.send_keys(:enter)
      sleep 0.3

      # Still empty: nothing was ever written in it, even while hidden again.
      message = find("#board_#{board.id} .inline-form__error", visible: :all)
      expect(message.text(:all)).to eq('')
      expect(field.value).to eq(typed)
    end
  end

  describe 'a card composer renewing the session' do
    it 'keeps what is typed while the fresh token is on its way' do
      visit board_path(board)
      find("#add-task-#{todo.id} .add-task__trigger").click
      field = find("#add-task-#{todo.id} .composer__field")
      field.set(typed)
      expire_session
      field.send_keys(:enter)
      sign_in_again_in_another_tab
      page.execute_script(<<~JS)
        const real = window.fetch
        const gate = new Promise((resolve) => { window.__open = resolve })
        window.fetch = async (input, options) => {
          if (input === '/') await gate
          return real(input, options)
        }
      JS

      field.send_keys(:enter)
      field.send_keys(' y más')
      page.execute_script('window.__open()')

      wait_until('the card') { Task.exists?(name: typed) }
      expect(page).to have_css('.task-card__name', text: typed)
      expect(field.value).to eq('y más')
    end
  end

  describe 'the label editor of the task dialog' do
    it 'keeps the typed label name when the session expired' do
      visit board_path(board)
      find('.task-card__name', text: 'Revisar PR').click
      click_button 'Editar etiquetas'
      field = find('.task-labels__new [data-label-name]')
      field.set(typed)
      expire_session
      click_button 'Crear etiqueta'

      expect(page).to have_css('.task-labels__error',
                               exact_text: "No se pudo guardar la etiqueta. #{signed_out_message}")
      expect(field.value).to eq(typed)

      sign_in_again_in_another_tab
      click_button 'Crear etiqueta'
      expect(page).to have_css('.label-option', text: typed)
    end
  end

  # D1: the dialog was opened before another tab deleted what it lists.
  describe 'a dialog listing what was deleted elsewhere' do
    let!(:label) { create(:label, board: board, name: 'Urgente') }
    let!(:item) { create(:checklist_item, task: task, text: 'Leer') }
    let!(:other_item) { create(:checklist_item, task: task, text: 'Probar') }

    it 'saves the rest' do
      task.update!(chosen_labels: [label])
      visit board_path(board)
      find('.task-card__name', text: 'Revisar PR').click
      within(dialog) { fill_in 'Nombre', with: typed }
      item.destroy!
      label.destroy!

      within(dialog) { click_button 'Guardar' }

      expect(page).to have_no_selector('dialog[open]')
      expect(task.reload.name).to eq(typed)
      expect(task.checklist_items.pluck(:text)).to eq(['Probar'])
      expect(task.labels).to be_empty
    end
  end
end
