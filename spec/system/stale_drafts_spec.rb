# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md, F1-F5: what was typed in a dialog or composer is
# not lost on leaving, and an old draft or a stale dialog never overwrites what
# was written since.
RSpec.describe 'Dialog drafts and stale dialogs', type: :system do
  include NoteDraftHelpers
  include HeldRequestHelpers
  include NativeDragHelper

  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:task) { create(:task, column: todo, name: 'Revisar PR', description: 'Ver comentarios') }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  # Whether the browser would ask before reloading or closing the tab.
  def warns_on_leave?
    page.evaluate_script(<<~JS)
      (() => {
        const event = new Event('beforeunload', { cancelable: true })
        window.dispatchEvent(event)
        return event.defaultPrevented
      })()
    JS
  end

  describe 'leaving with a dialog open (F1)' do
    before do
      visit root_path
      click_link 'Sprint 12'
      open_task('Revisar PR')
    end

    it 'closes it and keeps the draft on Back, and shows no broken dialog on Forward' do
      within(dialog) { fill_in 'Nombre', with: 'Sin guardar' }

      page.go_back
      expect(page).to have_current_path(root_path)
      expect(page).to have_no_css('dialog.task-detail-dialog', visible: :all)
      page.go_forward

      expect(page).to have_css('.board-view__title', text: 'Sprint 12')
      expect(page).to have_no_css('dialog.task-detail-dialog', visible: :all)
      open_task('Revisar PR')
      within(dialog) { expect(page).to have_field('Nombre', with: 'Sin guardar') }
      expect(page).to have_css('.task-detail-dialog__draft', text: 'Cambios sin guardar')
    end

    it 'does not bring back a cancelled dialog' do
      within(dialog) do
        fill_in 'Nombre', with: 'Descartado'
        click_button 'Cancelar'
      end

      page.go_back
      expect(page).to have_current_path(root_path)
      page.go_forward

      expect(page).to have_css('.board-view__title', text: 'Sprint 12')
      expect(page).to have_no_css('dialog.task-detail-dialog', visible: :all)
      open_task('Revisar PR')
      within(dialog) { expect(page).to have_field('Nombre', with: 'Revisar PR') }
    end

    it 'warns before a reload that would lose the edits' do
      expect(warns_on_leave?).to be(false)
      within(dialog) { fill_in 'Descripción', with: 'Sin guardar' }

      # chromedriver answers the browser's own prompt by itself: only the
      # request for it can be seen.
      expect(warns_on_leave?).to be(true)
    end

    it 'does not warn once the dialog is discarded' do
      within(dialog) do
        fill_in 'Descripción', with: 'Sin guardar'
        click_button 'Cancelar'
      end

      expect(warns_on_leave?).to be(false)
    end
  end

  describe '"Más opciones" that cannot load (F2)' do
    let(:composer) { "#add-task-#{todo.id} .composer__field" }
    let(:error) { "#add-task-#{todo.id} .composer__error" }

    before do
      visit board_path(board)
      open_card_composer(todo).send_keys('Con detalle')
    end

    def more
      within("#add-task-#{todo.id}") { click_button 'Más opciones' }
    end

    def expect_name_kept(message)
      expect(page).to have_css(error, exact_text: message)
      expect(find(composer).value).to eq('Con detalle')
      expect_no_dialog
    end

    def expect_no_dialog
      expect(page).to have_no_css('dialog[open]')
      expect(page).to have_no_content('Content missing')
    end

    def expect_prefilled_dialog
      expect(page).to have_selector('#new_task_name:focus')
      expect(find('#new_task_name').value).to eq('Con detalle')
      expect(page).to have_no_css(composer)
    end

    # The successful behavior: prefilled, and the composer emptied behind it.
    def expect_dialog_with_name
      expect_prefilled_dialog
      within(dialog) { click_button 'Cancelar' }
      expect(page).to have_css("#add-task-#{todo.id} .add-task__trigger:focus")
      expect(open_card_composer(todo).value).to eq('')
    end

    it 'keeps the name and says so while offline, and opens on retrying' do
      page.execute_script(<<~JS)
        window.__fetch = window.fetch
        window.fetch = () => Promise.reject(new TypeError('Failed to fetch'))
      JS
      more

      expect_name_kept('No se pudo abrir. Sin conexión. Inténtalo de nuevo cuando vuelva.')

      page.execute_script('window.fetch = window.__fetch')
      more
      expect_dialog_with_name
    end

    it 'keeps the name and asks to sign in when the session expired' do
      page.driver.browser.manage.delete_all_cookies
      more

      expect_name_kept('No se pudo abrir. Tu sesión terminó. El texto sigue aquí: ' \
                       'inicia sesión de nuevo en otra pestaña y vuelve a intentarlo.')
      expect(page).to have_current_path(board_path(board))
    end

    it 'keeps the name and says so when the column was deleted elsewhere' do
      todo.destroy!
      more

      expect_name_kept('No se pudo abrir. Ya no existe: se borró en otro lugar. ' \
                       'Copia el texto antes de recargar la página.')
    end

    it 'takes what was typed while the dialog was loading' do
      hold_requests('/tasks/new$', reads: true)
      more
      wait_for_held
      find(composer).send_keys(' y más')

      release_requests

      expect(page).to have_selector('#new_task_name:focus')
      expect(find('#new_task_name').value).to eq('Con detalle y más')
    end

    it 'does not open the dialog after the composer was left, and keeps the draft' do
      hold_requests('/tasks/new$', reads: true)
      more
      wait_for_held
      find('.board-view__title').click
      expect(page).to have_no_css(composer)

      release_requests
      sleep 0.5

      expect(page).to have_no_css('dialog[open]')
      expect(open_card_composer(todo).value).to eq('Con detalle')
    end
  end

  describe 'an old draft (F3)' do
    let!(:item) { create(:checklist_item, task: task, text: 'Leer') }
    let!(:second) { create(:checklist_item, task: task, text: 'Probar') }

    before { visit board_path(board) }

    def rename_card(name)
      open_rename("#task_#{task.id}")
      field = find("#task_#{task.id} .inline-form__input")
      field.set(name)
      field.send_keys(:enter)
      expect(page).to have_css("#task_#{task.id} .task-card__name", exact_text: name)
    end

    it 'skips a field written since, and keeps the rest' do
      open_task('Revisar PR')
      within(dialog) do
        fill_in 'Nombre', with: 'Nombre del borrador'
        fill_in 'Descripción', with: 'Descripción del borrador'
      end
      close_outside
      rename_card('Nombre nuevo')

      open_task('Nombre nuevo')

      within(dialog) do
        expect(page).to have_field('Nombre', with: 'Nombre nuevo')
        expect(page).to have_field('Descripción', with: 'Descripción del borrador')
        click_button 'Guardar'
      end
      expect(page).to have_no_selector('dialog[open]')
      expect(task.reload).to have_attributes(name: 'Nombre nuevo', description: 'Descripción del borrador')
    end

    it 'skips a checklist item written since, and keeps the other drafted ones' do
      open_task('Revisar PR')
      texts = all("#{dialog} .checklist__text")
      texts[0].set('Leer del borrador')
      texts[1].set('Probar del borrador')
      find("#{dialog} .checklist__new").set('A medias')
      close_outside
      item.update!(text: 'Leer nuevo', done: true)

      open_task('Revisar PR')

      expect(all("#{dialog} .checklist__text").map(&:value)).to eq(['Leer nuevo', 'Probar del borrador'])
      expect(all("#{dialog} .checklist__check").map(&:checked?)).to eq([true, false])
      expect(find("#{dialog} .checklist__new").value).to eq('A medias')
    end
  end

  describe 'a card moved while its dialog is open (F4)' do
    it 'stays in its new column after Guardar' do
      visit board_path(board)
      hold_requests('/move$')
      native_drag(find("#task_#{task.id}").native, find("#column-#{in_progress.id}-tasks").native,
                  wait_for_persist: false)
      wait_for_held
      open_task('Revisar PR')
      within(dialog) { expect(page).to have_select('Columna', selected: 'To Do') }
      release_requests
      wait_until('the move') { task.reload.column_id == in_progress.id }

      within(dialog) do
        fill_in 'Descripción', with: 'Tras moverla'
        click_button 'Guardar'
      end

      expect(page).to have_no_selector('dialog[open]')
      expect(task.reload).to have_attributes(column_id: in_progress.id, description: 'Tras moverla')
      expect(page).to have_css("#column-#{in_progress.id}-tasks #task_#{task.id}")
    end
  end

  describe 'labels not applied yet (F5)' do
    let!(:urgent) { create(:label, board: board, name: 'Urgente') }
    let!(:study) { create(:label, board: board, name: 'Estudio') }

    before do
      visit board_path(board)
      open_task('Revisar PR')
      click_button 'Editar etiquetas'
    end

    def row(label) = "#label-editor-#{label.id}"
    def name_field(label) = find("#{row(label)} [data-label-name]")
    def apply(label) = find("#{row(label)} [data-label-apply]").click
    def new_name = find('.task-labels__new [data-label-name]')

    def save
      within(dialog) { click_button 'Guardar' }
    end

    it 'applies a rename, a new color and a new label on Guardar' do
      name_field(urgent).set('Hoy')
      find("#{row(study)} [data-label-color]").find('option:last-child').select_option
      color = find("#{row(study)} [data-label-color]").value
      new_name.set('Casa')
      within(dialog) { fill_in 'Nombre', with: 'Renombrada' }

      save

      expect(page).to have_no_selector('dialog[open]')
      expect(urgent.reload.name).to eq('Hoy')
      expect(study.reload.color).to eq(color)
      expect(board.labels.reload.map(&:name)).to contain_exactly('Hoy', 'Estudio', 'Casa')
      expect(task.reload.name).to eq('Renombrada')
    end

    it 'keeps the dialog and the typed name when a label cannot be applied' do
      name_field(urgent).set('Estudio')
      click_button 'Editar etiquetas'
      within(dialog) { fill_in 'Nombre', with: 'Renombrada' }

      save

      expect(page).to have_css('.task-labels__error', exact_text: Label::DUPLICATE_NAME)
      expect(name_field(urgent).value).to eq('Estudio')
      expect(page).to have_selector(dialog)
      expect(task.reload.name).to eq('Revisar PR')

      name_field(urgent).set('Hoy')
      save
      expect(page).to have_no_selector('dialog[open]')
      expect(urgent.reload.name).to eq('Hoy')
      expect(task.reload.name).to eq('Renombrada')
    end

    it 'applies the second of two quick renames after the first' do
      hold_requests('/labels/')
      name_field(urgent).set('Hoy')
      apply(urgent)
      wait_for_held
      name_field(study).set('Mañana')
      apply(study)

      release_requests

      wait_until('both renames') { [urgent.reload.name, study.reload.name] == %w[Hoy Mañana] }
    end

    it 'saves the task after the label applications under way' do
      hold_requests('/labels/')
      name_field(urgent).set('Hoy')
      apply(urgent)
      wait_for_held
      save
      expect(task.reload.name).to eq('Revisar PR')

      release_requests

      expect(page).to have_no_selector('dialog[open]')
      expect(urgent.reload.name).to eq('Hoy')
    end

    it 'keeps what is typed after Aplicar while it is on its way' do
      hold_requests('/labels/')
      name_field(urgent).set('Hoy')
      apply(urgent)
      wait_for_held
      name_field(urgent).send_keys(' mismo')

      release_requests

      expect(page).to have_css('.label-option', text: /\AHoy\z/)
      sleep 0.3
      expect(name_field(urgent).value).to eq('Hoy mismo')
    end

    it 'keeps a new label name typed while the previous one is being created' do
      hold_requests('/labels$')
      new_name.set('Casa')
      click_button 'Crear etiqueta'
      wait_for_held
      new_name.send_keys(' grande')

      release_requests

      expect(page).to have_css('.label-option', text: /\ACasa\z/)
      sleep 0.3
      expect(new_name.value).to eq('Casa grande')
    end
  end
end
