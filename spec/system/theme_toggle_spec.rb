# frozen_string_literal: true

require 'rails_helper'

# visual-improvements V3 (S3): signed-in users choose the theme in the
# sidebar's "Configuración" dialog (boards-redesign B14) (the floating toggle only remains on signed-out
# pages — see the last contexts). Since boards-redesign B13 that control is
# the Claro / Oscuro / Cálido radio group (Cálido: warm_theme_spec.rb); the
# same `theme` Stimulus controller flips html[data-theme] and writes the
# `theme` cookie.
RSpec.describe 'Theme toggle', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'toggler@example.com', password: password, password_confirmation: password).tap(&:confirm)
  end

  before do
    driven_by(:selenium_chrome_headless)
    # Pin the browser's OS-level preference so toggle-mechanics assertions
    # below don't depend on the host machine's/headless default color scheme.
    emulate_prefers_color_scheme('light')
  end

  def emulate_prefers_color_scheme(scheme)
    page.driver.browser.execute_cdp(
      'Emulation.setEmulatedMedia',
      features: [{ name: 'prefers-color-scheme', value: scheme }]
    )
  end

  def login!
    login_as(user, password)
  end

  def open_settings
    find('.sidebar-settings__trigger').click
    expect(page).to have_selector('dialog.settings-dialog[open]')
  end

  def choose_theme(label)
    open_settings
    choose(label, allow_label_click: true)
    # Close the dialog again (Escape): it is modal, so a second choice within
    # the same page must reopen through a closed dialog.
    page.driver.browser.action.send_keys(:escape).perform
    expect(page).to have_no_selector('dialog.settings-dialog[open]', visible: :all)
  end

  def theme_cookie
    page.driver.browser.manage.all_cookies.find { |cookie| cookie[:name] == 'theme' }
  end

  def computed_background
    page.evaluate_script(
      "getComputedStyle(document.documentElement).getPropertyValue('--color-background').trim()"
    ).downcase
  end

  context 'signed-in (the theme is chosen in the settings dialog)' do
    before { login! }

    it 'writes a theme=dark cookie (1yr, SameSite=Lax) and reflects it immediately' do
      choose_theme('Oscuro')

      expect(page).to have_selector('html[data-theme="dark"]', visible: :all)
      expect(theme_cookie).not_to be_nil
      expect(theme_cookie[:same_site]).to eq('Lax')
      expect(theme_cookie[:expires].to_time).to be_within(2.days).of(1.year.from_now)
    end

    it 'persists the chosen theme across a reload' do
      choose_theme('Oscuro')

      visit current_path

      expect(page).to have_selector('html[data-theme="dark"]', visible: :all)
    end

    it 'goes back to light' do
      choose_theme('Oscuro')
      choose_theme('Claro')

      expect(page).to have_selector('html[data-theme="light"]', visible: :all)
      expect(theme_cookie[:value]).to eq('light')
    end

    it 'no longer renders the floating .theme-toggle for a signed-in user' do
      expect(page).not_to have_selector('.theme-toggle')
    end
  end

  context 'signed-out (the floating toggle stays on pages without a sidebar)' do
    before { visit new_user_session_path }

    it 'keeps a working floating toggle on the login page' do
      expect(page).to have_selector('.theme-toggle')

      find('.theme-toggle').click

      expect(page).to have_selector('html[data-theme="dark"]', visible: :all)
      expect(theme_cookie[:value]).to eq('dark')
    end

    it 'toggles back to light on a second activation' do
      find('.theme-toggle').click
      find('.theme-toggle').click

      expect(page).to have_selector('html[data-theme="light"]', visible: :all)
      expect(theme_cookie[:value]).to eq('light')
    end

    it 'shows the sun icon in light mode and swaps to the moon icon on toggle' do
      expect(page).to have_selector('[data-theme-target="sunIcon"]:not(.hidden)', visible: :all)
      expect(page).to have_selector('[data-theme-target="moonIcon"].hidden', visible: :all)

      find('.theme-toggle').click

      expect(page).to have_selector('[data-theme-target="sunIcon"].hidden', visible: :all)
      expect(page).to have_selector('[data-theme-target="moonIcon"]:not(.hidden)', visible: :all)
    end
  end

  it 'honors prefers-color-scheme when no cookie has been set' do
    login!
    emulate_prefers_color_scheme('dark')

    visit current_path

    expect(computed_background).to eq('#0f172a')
  end

  it 'honors prefers-color-scheme: light when no cookie has been set' do
    login!

    expect(computed_background).to eq('#f5f7fa')
  end
end
