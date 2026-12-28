# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B13 (S16): "Cálido", a third theme in the settings dialog with
# Suave / Medio / Fuerte intensity, applied to the whole app and remembered in
# cookies like the light and dark choice.
RSpec.describe 'Warm theme', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    emulate_prefers_color_scheme('light')
  end

  def emulate_prefers_color_scheme(scheme)
    page.driver.browser.execute_cdp('Emulation.setEmulatedMedia',
                                    features: [{ name: 'prefers-color-scheme', value: scheme }])
  end

  def open_settings
    find('.sidebar-settings__trigger').click
    expect(page).to have_selector('dialog.settings-dialog[open]')
  end

  def close_settings
    click_button 'Listo'
    expect(page).to have_no_selector('dialog.settings-dialog[open]', visible: :all)
  end

  # The radios are drawn over by their cards and segments.
  def pick(label)
    choose(label, allow_label_click: true)
  end

  def expect_checked(label)
    expect(page).to have_checked_field(label, visible: :all)
  end

  def cookie(name)
    page.driver.browser.manage.all_cookies.find { |item| item[:name] == name }
  end

  def add_cookie(name, value)
    page.driver.browser.manage.add_cookie(name: name, value: value)
  end

  def token(name)
    page.evaluate_script(
      "getComputedStyle(document.documentElement).getPropertyValue('--color-#{name}').trim().toUpperCase()"
    )
  end

  def expect_html(theme, intensity)
    expect(page).to have_selector("html[data-theme='#{theme}'][data-theme-intensity='#{intensity}']", visible: :all)
  end

  def dialog_on_screen?
    page.evaluate_script(<<~JS)
      (() => {
        const r = document.querySelector('.settings-dialog').getBoundingClientRect()
        return r.top >= 0 && r.bottom <= window.innerHeight && r.left >= 0 && r.right <= window.innerWidth
      })()
    JS
  end

  describe 'in the settings dialog' do
    let!(:other_board) { create(:board, user: user, name: 'Sprint 13') }

    before do
      login_as(user, password)
      visit board_path(board)
      open_settings
    end

    it 'offers Claro, Oscuro and Cálido, and hides the intensity unless Cálido is active' do
      within('.settings-dialog') do
        expect(page).to have_selector('h3', exact_text: 'Tema')
        %w[Claro Oscuro Cálido].each { |label| expect(page).to have_field(label, type: 'radio', visible: :all) }
        expect_checked('Claro')
        expect(page).to have_no_selector('label', text: 'Suave')
        expect(page).to have_no_selector('h3', text: 'Intensidad')
      end
      expect(cookie('theme')).to be_nil
    end

    it 'applies Cálido at once, at the medium intensity, and remembers it for a year' do
      pick('Cálido')

      expect_html('warm', 'medium')
      expect(token('background')).to eq('#F4E8C4')
      expect(cookie('theme')).to include(value: 'warm', same_site: 'Lax')
      expect(cookie('theme')[:expires].to_time).to be_within(2.days).of(1.year.from_now)
      expect(page).to have_selector('h3', exact_text: 'Intensidad del cálido')
      expect_checked('Medio')
    end

    it 'applies each intensity and remembers it' do
      pick('Cálido')

      { 'Suave' => %w[soft #FAF4E4], 'Fuerte' => %w[strong #EDD99B], 'Medio' => %w[medium #F4E8C4] }
        .each do |label, (value, background)|
          pick(label)

          expect_html('warm', value)
          expect(token('background')).to eq(background)
          expect(cookie('theme_intensity')).to include(value: value, same_site: 'Lax')
        end
      expect(cookie('theme_intensity')[:expires].to_time).to be_within(2.days).of(1.year.from_now)
    end

    it 'goes back to light and dark, hiding the intensity again' do
      pick('Cálido')
      pick('Oscuro')

      expect(page).to have_selector("html[data-theme='dark']", visible: :all)
      expect(token('background')).to eq('#0F172A')
      expect(page).to have_no_selector('label', text: 'Suave')

      pick('Claro')

      expect(token('background')).to eq('#F5F7FA')
      expect(cookie('theme')[:value]).to eq('light')
    end

    it 'keeps the dialog on screen when the intensity appears' do
      expect(dialog_on_screen?).to be(true)

      pick('Cálido')

      expect(page).to have_selector('label', text: 'Fuerte')
      expect(dialog_on_screen?).to be(true)
    end

    it 'works from the keyboard' do
      find_field('Claro', visible: :all).send_keys(:arrow_down)
      expect_html('dark', 'medium')

      find_field('Oscuro', visible: :all).send_keys(:arrow_down)
      expect_html('warm', 'medium')

      find_field('Medio', visible: :all).send_keys(:arrow_down)
      expect_html('warm', 'strong')
    end

    it 'has options at least 32px tall, the whole card or segment clickable' do
      pick('Cálido')

      options = page.all('.settings-dialog [data-controller="theme"] label')
      heights = options.map { |el| el['offsetHeight'].to_i }
      expect(heights.size).to eq(6)
      expect(heights).to all(be >= 32)

      find('.settings-dialog label', text: 'Suave').click
      expect_html('warm', 'soft')
      # A click anywhere on a card, away from its name, picks its theme.
      swatch = find('.settings-theme', text: 'Oscuro').find('.settings-theme__swatch')
      page.driver.browser.action.move_to(swatch.native).click.perform
      expect_html('dark', 'soft')
    end

    it 'keeps the choice across Turbo visits, Back and a full reload' do
      pick('Cálido')
      pick('Fuerte')
      close_settings
      page.execute_script('window.sameDocument = true')

      click_link 'Sprint 13'
      expect(page).to have_selector('.board-view__title', text: 'Sprint 13')
      expect(page.evaluate_script('window.sameDocument')).to be(true)
      expect_html('warm', 'strong')

      page.go_back
      expect(page).to have_selector('.board-view')
      expect(page).to have_no_selector('dialog[open]', visible: :all)
      open_settings
      expect(page).to have_checked_field('Cálido', visible: :all)
      expect(page).to have_checked_field('Fuerte', visible: :all)

      visit board_path(board)
      expect_html('warm', 'strong')
      expect(token('background')).to eq('#EDD99B')
      open_settings
      expect(page).to have_checked_field('Cálido', visible: :all)
      expect(page).to have_checked_field('Fuerte', visible: :all)
    end
  end

  describe 'with a computer set to dark mode' do
    before do
      emulate_prefers_color_scheme('dark')
      login_as(user, password)
    end

    it 'follows it until a theme is chosen' do
      visit board_path(board)
      open_settings

      expect(token('background')).to eq('#0F172A')
      expect(page).to have_checked_field('Oscuro', visible: :all)
      expect(cookie('theme')).to be_nil
    end

    it 'shows Cálido with its own colors, including overdue dates and complete checklists' do
      todo = board.columns.find_by(name: 'To Do')
      task = create(:task, column: todo, name: 'Vencida', due_on: Date.current - 3)
      create(:checklist_item, task: task, done: true)
      add_cookie('theme', 'warm')
      visit board_path(board)

      expect(token('background')).to eq('#F4E8C4')
      expect(page.evaluate_script('getComputedStyle(document.documentElement).colorScheme')).to eq('light')
      expect(color_of('.task-card__due--overdue')).to eq(rgb_of('--color-error-strong'))
      expect(color_of('.task-card__checklist--complete')).to eq(rgb_of('--color-success-strong'))
    end

    def color_of(selector)
      page.evaluate_script('getComputedStyle(document.querySelector(arguments[0])).color', selector)
    end

    def rgb_of(name)
      page.evaluate_script(<<~JS, name)
        (() => {
          const probe = document.body.appendChild(document.createElement('i'))
          probe.style.color = `var(${arguments[0]})`
          const color = getComputedStyle(probe).color
          probe.remove()
          return color
        })()
      JS
    end
  end

  describe 'on signed-out pages' do
    it 'keeps the theme and intensity after signing out' do
      login_as(user, password)
      open_settings
      pick('Cálido')
      pick('Suave')
      close_settings
      click_button 'Cerrar sesión'

      expect(page).to have_selector('.auth-card')
      expect_html('warm', 'soft')
      expect(token('background')).to eq('#FAF4E4')
    end

    it 'can still be switched to dark with the floating toggle' do
      visit new_user_session_path
      add_cookie('theme', 'warm')
      visit new_user_session_path
      expect(page).to have_selector('[data-theme-target="sunIcon"]:not(.hidden)', visible: :all)

      find('.theme-toggle').click

      expect(page).to have_selector("html[data-theme='dark']", visible: :all)
      expect(cookie('theme')[:value]).to eq('dark')
    end
  end

  # Every piece of text on the main screens, measured in the browser against
  # the background it really sits on.
  describe 'text contrast on screen' do
    # rubocop:disable Metrics/MethodLength -- one in-browser script
    def low_contrast
      page.evaluate_script(<<~JS)
        (() => {
          const canvas = document.createElement('canvas').getContext('2d', { willReadFrequently: true })
          const rgba = (color) => {
            canvas.clearRect(0, 0, 1, 1)
            canvas.fillStyle = color
            canvas.fillRect(0, 0, 1, 1)
            return [...canvas.getImageData(0, 0, 1, 1).data].map((v, i) => i === 3 ? v / 255 : v)
          }
          const over = (front, back) => [0, 1, 2].map((i) => front[i] * front[3] + back[i] * (1 - front[3]))
          const luminance = (rgb) => {
            const [r, g, b] = rgb.map((v) => v / 255 <= 0.03928 ? v / 255 / 12.92 : ((v / 255 + 0.055) / 1.055) ** 2.4)
            return 0.2126 * r + 0.7152 * g + 0.0722 * b
          }
          const backgroundOf = (element) => {
            for (let el = element; el; el = el.parentElement) {
              const color = rgba(getComputedStyle(el).backgroundColor)
              if (color[3] === 1) return color
            }
            return rgba(getComputedStyle(document.body).backgroundColor)
          }
          const bad = []
          for (const element of document.querySelectorAll('body *')) {
            const text = [...element.childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent).join('').trim()
              || (element.matches('input:not([type=radio]):not([type=checkbox]), textarea') && element.value)
            if (!text || element.closest('[hidden], option, script, .task-card__sr, .skip-link, :disabled')) continue
            const box = element.getBoundingClientRect()
            if (!box.width || !box.height || getComputedStyle(element).visibility === 'hidden') continue
            const ratio = (() => {
              const background = backgroundOf(element)
              const one = luminance(over(rgba(getComputedStyle(element).color), background))
              const two = luminance(background)
              return (Math.max(one, two) + 0.05) / (Math.min(one, two) + 0.05)
            })()
            if (ratio < 4.5) bad.push(`${element.tagName}.${element.className} "${text.slice(0, 20)}" ${ratio.toFixed(2)}`)
          }
          return bad
        })()
      JS
    end
    # rubocop:enable Metrics/MethodLength

    let!(:todo) { board.columns.find_by(name: 'To Do') }
    let!(:task) do
      create(:task, column: todo, name: 'Vencida', description: 'Detalle', due_on: Date.current - 3).tap do |item|
        Label::COLORS.each { |color| item.labels << create(:label, board: board, name: color, color: color) }
        create(:checklist_item, task: item, done: true)
        create(:task, column: board.columns.find_by(name: 'Done'), name: 'Hecha', due_on: Date.current - 3)
      end
    end
    let!(:note) { create(:note, folder: create(:folder, user: user, name: 'Carpeta'), title: 'Apuntes') }

    it 'is measured by a check that does report unreadable text' do
      visit new_user_session_path
      page.execute_script("document.querySelector('.auth-card__heading').style.color = 'var(--color-muted)'")

      expect(low_contrast).to contain_exactly(a_string_including('auth-card__heading'))
    end

    %w[soft medium strong].each do |intensity|
      it "reaches 4.5:1 at the #{intensity} intensity" do
        visit new_user_session_path
        add_cookie('theme', 'warm')
        add_cookie('theme_intensity', intensity)
        visit new_user_session_path
        expect_html('warm', intensity)
        expect(low_contrast).to eq([])

        login_as(user, password)
        visit board_path(board)
        open_settings
        expect(low_contrast).to eq([])
        find('.settings-dialog [role="tab"]', text: 'Notas').click
        expect(low_contrast).to eq([])
        close_settings
        first('.add-task__trigger').click
        expect(low_contrast).to eq([])

        find('.task-card__name', text: 'Vencida').click
        expect(page).to have_selector('dialog.task-detail-dialog[open]')
        expect(low_contrast).to eq([])

        visit note_path(note)
        expect(page).to have_selector('.note-editor__document .ProseMirror')
        expect(low_contrast).to eq([])
      end
    end
  end
end
