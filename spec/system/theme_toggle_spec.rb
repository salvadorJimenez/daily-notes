# frozen_string_literal: true

require 'rails_helper'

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
    login_as(user, password)
  end

  def login_as(user, password)
    visit new_user_session_path
    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'
  end

  def emulate_prefers_color_scheme(scheme)
    page.driver.browser.execute_cdp(
      'Emulation.setEmulatedMedia',
      features: [{ name: 'prefers-color-scheme', value: scheme }]
    )
  end

  def theme_cookie
    page.driver.browser.manage.all_cookies.find { |cookie| cookie[:name] == 'theme' }
  end

  def computed_background
    page.evaluate_script(
      "getComputedStyle(document.documentElement).getPropertyValue('--color-background').trim()"
    ).downcase
  end

  it 'writes a theme=dark cookie (1yr, SameSite=Lax) and reflects it immediately' do
    click_button 'Toggle theme'

    expect(page).to have_selector('html[data-theme="dark"]', visible: :all)
    expect(theme_cookie).not_to be_nil
    expect(theme_cookie[:same_site]).to eq('Lax')
    expect(theme_cookie[:expires].to_time).to be_within(2.days).of(1.year.from_now)
  end

  it 'persists the toggled theme across a reload' do
    click_button 'Toggle theme'

    visit current_path

    expect(page).to have_selector('html[data-theme="dark"]', visible: :all)
  end

  it 'toggles back to light on a second activation' do
    click_button 'Toggle theme'
    click_button 'Toggle theme'

    expect(page).to have_selector('html[data-theme="light"]', visible: :all)
    expect(theme_cookie[:value]).to eq('light')
  end

  it 'honors prefers-color-scheme when no cookie has been set' do
    emulate_prefers_color_scheme('dark')

    visit current_path

    expect(computed_background).to eq('#0f172a')
  end

  it 'honors prefers-color-scheme: light when no cookie has been set' do
    visit current_path

    expect(computed_background).to eq('#f5f7fa')
  end
end
