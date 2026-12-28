# frozen_string_literal: true

require 'rails_helper'

# visual-improvements V3 (S3) and boards-redesign B14 (S17): the sidebar's
# settings button opens the "Configuración" modal dialog, with the theme
# ("Apariencia": Claro / Oscuro / Cálido, warm_theme_spec.rb) and the note
# display preferences ("Notas": Tipografía / Tamaño de texto / Interlineado /
# Ancho del documento), each with its title and description. Real browser
# driver (selenium_chrome_headless): choosing a radio must change the computed
# style of the OPEN note editor behind the dialog immediately (live
# data-note-* attributes on <html>), the choice must survive a full reload
# (server-rendered attributes), and the floating .theme-toggle must be gone
# for signed-in users while the in-dialog choice still flips html[data-theme]
# + the cookie.
RSpec.describe 'Settings dialog', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Alfa') }
  let!(:note) { create(:note, folder: folder, title: 'Alfa nota 0') }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    # Pin the browser's OS-level preference (like theme_toggle_spec.rb) so
    # the in-dialog theme choice starts from a known light state regardless
    # of the host machine's color scheme.
    page.driver.browser.execute_cdp(
      'Emulation.setEmulatedMedia',
      features: [{ name: 'prefers-color-scheme', value: 'light' }]
    )
    login_as(user, password)
  end

  def open_settings(tab = nil)
    find('.sidebar-settings__trigger').click
    expect(page).to have_selector('dialog.settings-dialog[open]')
    select_tab(tab) if tab
  end

  def select_tab(name)
    find('.settings-dialog [role="tab"]', text: name).click
  end

  def pick(id)
    choose(id, allow_label_click: true)
  end

  def press(*keys)
    page.driver.browser.action.send_keys(*keys).perform
  end

  def expect_closed
    expect(page).to have_no_selector('dialog.settings-dialog[open]', visible: :all)
    expect(page.evaluate_script("document.activeElement.matches('.sidebar-settings__trigger')")).to be(true)
  end

  def computed_style(selector, property)
    page.evaluate_script(
      'getComputedStyle(document.querySelector(arguments[0])).getPropertyValue(arguments[1])', selector, property
    )
  end

  def preview_style(property)
    computed_style('.settings-preview__sheet', property)
  end

  def wait_for_preference(column, value)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    until user.reload.public_send(column) == value
      raise "PATCH /preference did not persist #{column} within 5s" if deadline_passed?(deadline)

      sleep 0.05
    end
  end

  # Each setting is a radio group named by its title and described by its text.
  def expect_setting(title, description, options)
    heading = find('.settings-dialog h3', exact_text: title)
    group = find(".settings-dialog [role='radiogroup'][aria-labelledby='#{heading[:id]}']")
    expect(page).to have_selector("##{group['aria-describedby']}", exact_text: description)
    expect(option_names(group)).to eq(options)
  end

  def option_names(group)
    group.all('label').map { |label| label.text.lines.first.strip }
  end

  describe 'the dialog' do
    before do
      visit note_path(note)
      open_settings
    end

    it 'is a modal named Configuración that says where each setting is kept' do
      expect(page.evaluate_script("document.querySelector('.settings-dialog').matches(':modal')")).to be(true)
      title_id = find('.settings-dialog')['aria-labelledby']
      expect(page).to have_selector("##{title_id}", exact_text: 'Configuración')
      expect(page).to have_text('Los cambios se aplican y se guardan al instante.')
      expect(page).to have_text('Las opciones de notas se guardan en tu cuenta; el tema, en este navegador.')
      expect(find('.sidebar-settings__trigger')['aria-label']).to eq('Configuración')
    end

    it 'shows the Apariencia section first, with the theme setting' do
      expect_setting('Tema', 'Los colores de toda la aplicación, incluidos tus tableros y notas.',
                     %w[Claro Oscuro Cálido])
      expect(page).to have_text('Fondo blanco, ideal de día.')
      expect(page).to have_text('Para ambientes con poca luz.')
      expect(page).to have_text('Tonos amarillentos que cansan menos la vista.')
      expect(page).to have_no_text('Tipografía')

      choose('Cálido', allow_label_click: true)

      expect_setting('Intensidad del cálido',
                     'Cuánto amarillo tiene el tema Cálido. Sube la intensidad si el blanco todavía te molesta.',
                     %w[Suave Medio Fuerte])
    end

    it 'has the four note settings and the preview in the Notas section' do
      select_tab('Notas')

      expect(page).to have_text('VISTA PREVIA DE UNA NOTA')
      expect_setting('Tipografía', 'La letra del contenido de tus notas. Los menús no cambian.',
                     %w[Sans Serif Mono])
      expect_setting('Tamaño de texto', 'Qué tan grande se lee el texto y sus títulos.',
                     ['Pequeño', 'Normal', 'Grande', 'Muy grande'])
      expect_setting('Interlineado', 'El espacio entre renglones. Más amplio cansa menos en textos largos.',
                     %w[Compacto Normal Amplio])
      expect_setting('Ancho del documento', 'Cuánto ocupa la nota a lo ancho de la pantalla.',
                     %w[Angosto Normal Ancho Completo])
      expect(page).to have_no_text('Los colores de toda la aplicación')
    end

    it 'has accessible tabs: one tab stop, selection that follows the arrows, Home and End' do
      expect(page).to have_selector('[role="tablist"][aria-label="Secciones"][aria-orientation="vertical"]')
      expect_selected('Apariencia', 'Notas')
      expect(page.evaluate_script('document.activeElement.textContent.trim()')).to eq('Apariencia')

      { arrow_down: 'Notas', arrow_up: 'Apariencia', arrow_right: 'Notas', arrow_left: 'Apariencia',
        end: 'Notas', home: 'Apariencia' }.each do |key, name|
        press(key)
        expect_selected(name, name == 'Notas' ? 'Apariencia' : 'Notas')
        expect(page.evaluate_script('document.activeElement.textContent.trim()')).to eq(name)
      end

      press(:arrow_down, :tab)
      expect(page.evaluate_script("document.activeElement.matches('input[name=note_font]')")).to be(true)
      press(:arrow_right)
      expect(page).to have_selector('html[data-note-font="serif"]', visible: :all)
      wait_for_preference(:note_font, 'serif')
    end

    def expect_selected(name, other)
      expect_tab(name, selected: 'true', tabindex: '0')
      expect_tab(other, selected: 'false', tabindex: '-1')
      tab = find('[role="tab"]', text: name)
      expect(page).to have_selector("##{tab['aria-controls']}[role='tabpanel'][aria-labelledby='#{tab[:id]}']")
      expect(page).to have_selector('.settings-dialog [role="tabpanel"]', count: 1)
    end

    def expect_tab(name, selected:, tabindex:)
      expect(page).to have_selector("[role='tab'][aria-selected='#{selected}'][tabindex='#{tabindex}']", text: name)
    end
  end

  describe 'opening and closing' do
    before { visit note_path(note) }

    it 'closes with Listo, returning focus to the trigger' do
      open_settings
      click_button 'Listo'

      expect_closed
    end

    it 'closes with ×, returning focus to the trigger' do
      open_settings
      find('.settings-dialog button[aria-label="Cerrar"]').click

      expect_closed
    end

    it 'opens from the keyboard and closes with Esc, returning focus to the trigger' do
      find('.sidebar-settings__trigger').send_keys(:enter)
      expect(page).to have_selector('dialog.settings-dialog[open]')
      press(:escape)

      expect_closed
    end

    it 'closes on a click on the backdrop, returning focus to the trigger' do
      open_settings
      page.driver.browser.action.move_to_location(10, 10).click.perform

      expect_closed
    end

    it 'stays open on a click inside, or on a press that only ends outside' do
      open_settings
      find('.settings-dialog__title').click
      title = find('.settings-dialog__title').native
      page.driver.browser.action.move_to(title).click_and_hold.move_to_location(10, 10).release.perform

      expect(page).to have_selector('dialog.settings-dialog[open]')
    end

    it 'is never restored open after browser Back or forward' do
      create(:note, folder: folder, title: 'Alfa nota 1')
      visit note_path(note)
      click_link 'Alfa nota 1'
      expect(page).to have_selector('.note-editor__title', text: 'Alfa nota 1')
      page.execute_script('window.sameDocument = true')
      open_settings

      page.go_back
      expect(page).to have_selector('.note-editor__title', text: 'Alfa nota 0')
      expect(page).to have_no_selector('dialog[open]', visible: :all)

      page.go_forward
      expect(page).to have_selector('.note-editor__title', text: 'Alfa nota 1')
      expect(page).to have_no_selector('dialog[open]', visible: :all)
      expect(page.evaluate_script('window.sameDocument')).to be(true)

      open_settings
      click_button 'Listo'
      expect_closed
    end
  end

  describe 'the note settings' do
    it 'applies Tipografía to the open note editor immediately' do
      visit note_path(note)
      open_settings('Notas')
      pick('note_font_mono')

      expect(computed_style('.note-editor', 'font-family')).to include('JetBrains Mono')
      expect(preview_style('font-family')).to include('JetBrains Mono')
    end

    it 'applies Tamaño de texto to the open note editor immediately' do
      visit note_path(note)
      open_settings('Notas')
      pick('note_text_size_lg')

      expect(computed_style('.note-editor__document .ProseMirror', 'font-size')).to eq('18px')
      expect(preview_style('font-size')).to eq('18px')
    end

    it 'applies Interlineado to the open note editor immediately' do
      visit note_path(note)
      open_settings('Notas')
      pick('note_line_height_roomy')

      expect(computed_style('.note-editor__document .ProseMirror', 'line-height')).to eq('30.4px')
      expect(preview_style('line-height')).to eq('30.4px')
    end

    it 'applies Ancho del documento to the open note editor immediately' do
      visit note_path(note)
      open_settings('Notas')
      pick('note_width_wide')

      expect(computed_style('.note-editor', 'max-width')).to eq('900px')
      expect(preview_style('max-width')).to eq('90%')
    end

    it 'previews the saved values on the first open' do
      user.update!(note_font: 'serif', note_text_size: 'xl', note_line_height: 'compact', note_width: 'narrow')
      visit note_path(note)
      open_settings('Notas')

      expect(preview_style('font-family')).to include('Lora')
      expect(preview_style('font-size')).to eq('20px')
      expect(preview_style('line-height')).to eq('28px')
      expect(preview_style('max-width')).to eq('55%')
      %w[note_font_serif note_text_size_xl note_line_height_compact note_width_narrow].each do |id|
        expect(page).to have_checked_field(id, visible: :all)
      end
    end

    it 'survives a full reload (server-rendered data attributes + checked radio)' do
      visit note_path(note)
      open_settings('Notas')
      pick('note_width_wide')

      # The live-apply PATCH is a fire-and-forget fetch; wait for it to land
      # before the reload exercises the server-rendered attributes.
      wait_for_preference(:note_width, 'wide')

      visit note_path(note)

      expect(computed_style('.note-editor', 'max-width')).to eq('900px')

      open_settings('Notas')
      expect(page).to have_checked_field('note_width_wide', visible: :all)
    end

    it 'keeps showing the current choice on browser Back to an older page' do
      create(:note, folder: folder, title: 'Alfa nota 1')
      visit note_path(note)
      click_link 'Alfa nota 1'
      expect(page).to have_selector('.note-editor__title', text: 'Alfa nota 1')
      page.execute_script('window.sameDocument = true')
      open_settings('Notas')
      pick('note_width_full')
      wait_for_preference(:note_width, 'full')

      page.go_back
      expect(page).to have_selector('.note-editor__title', text: 'Alfa nota 0')
      expect(page.evaluate_script('window.sameDocument')).to be(true)
      open_settings('Notas')

      expect(page).to have_checked_field('note_width_full', visible: :all)
    end

    it 'keeps a serif/mono note on its own font while the global choice applies to sans notes' do
      note.update!(font_family: 'serif')

      visit note_path(note)
      open_settings('Notas')
      pick('note_font_mono')

      expect(computed_style('.note-editor', 'font-family')).to include('Lora')
    end
  end

  it 'flips html[data-theme] and writes the theme cookie from the in-dialog choice' do
    visit note_path(note)
    open_settings

    expect(page).not_to have_selector('.theme-toggle')

    choose('Oscuro', allow_label_click: true)

    expect(page).to have_selector('html[data-theme="dark"]', visible: :all)
    cookie = page.driver.browser.manage.all_cookies.find { |c| c[:name] == 'theme' }
    expect(cookie[:value]).to eq('dark')
  end

  describe 'on small windows' do
    before { visit note_path(note) }

    after { page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride') }

    def resize(width, height)
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride',
                                      width: width, height: height, deviceScaleFactor: 1, mobile: false)
    end

    # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
    def layout
      page.evaluate_script(<<~JS)
        (() => {
          const dialog = document.querySelector('.settings-dialog')
          const box = dialog.getBoundingClientRect()
          const body = dialog.querySelector('.settings-dialog__body')
          const tabs = [...dialog.querySelectorAll('[role=tab]')].map((tab) => tab.getBoundingClientRect())
          const clipped = [...body.querySelectorAll('label'), ...dialog.querySelectorAll('button')]
            .filter((el) => el.getBoundingClientRect().width)
            .filter((el) => {
              const r = el.getBoundingClientRect()
              return r.left < box.left || r.right > box.right
            }).map((el) => el.textContent.trim())
          return {
            onScreen: box.top >= 0 && box.left >= 0 && box.bottom <= innerHeight && box.right <= innerWidth,
            scrolls: body.scrollHeight > body.clientHeight,
            sideways: body.scrollWidth > body.clientWidth,
            navOnTop: tabs[1].top === tabs[0].top && tabs[0].bottom <= body.getBoundingClientRect().top,
            clipped
          }
        })()
      JS
    end
    # rubocop:enable Metrics/MethodLength

    it 'scrolls inside the dialog on a short window' do
      resize(1200, 420)
      open_settings('Notas')

      expect(layout).to include('onScreen' => true, 'scrolls' => true, 'clipped' => [])
      pick('note_width_full')
      expect(page).to have_selector('html[data-note-width="full"]', visible: :all)
      expect(layout).to include('onScreen' => true)
    end

    it 'puts the sections on top and stacks the rows on a narrow screen' do
      open_settings
      resize(375, 700)

      expect(layout).to include('onScreen' => true, 'navOnTop' => true, 'sideways' => false, 'clipped' => [])
      expect(page).to have_selector('[role="tablist"][aria-orientation="horizontal"]')

      select_tab('Notas')

      expect(layout).to include('onScreen' => true, 'sideways' => false, 'clipped' => [])
      pick('note_text_size_xl')
      expect(page).to have_selector('html[data-note-size="xl"]', visible: :all)
    end
  end
end
