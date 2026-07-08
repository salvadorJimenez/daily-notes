# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'devise/sessions/new (Log In screen)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'login-screen@example.com', password: password,
                 password_confirmation: password).tap(&:confirm)
  end

  before { driven_by(:selenium_chrome_headless) }

  it 'renders the Auth Card with the exact fields, copy, and no sign-up link (spec: Log In renders correct fields)' do
    visit new_user_session_path

    within('.auth-card') do
      expect(page).to have_content('Iniciar sesión')
      expect(page).to have_field('Email')
      expect(page).to have_field('Contraseña')
      expect(page).to have_field('Recordarme', type: 'checkbox')
      expect(page).to have_button('Iniciar sesión')
      expect(page).to have_link('¿Olvidaste tu contraseña?')
      expect(page).to have_link('¿No recibiste las instrucciones de confirmación?')
      expect(page).to have_no_link('Crear cuenta')
    end
  end

  it 'shows a styled generic flash (not a per-field error) on bad credentials' do
    visit new_user_session_path

    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: 'totally-wrong'
    click_button 'Iniciar sesión'

    expect(page).to have_selector('.flash.flash-alert', text: 'Invalid email or password.')
    expect(page).to have_no_selector('[aria-invalid="true"]')
  end

  it 'logs in and redirects to the authenticated root on valid credentials' do
    visit new_user_session_path

    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'

    expect(page).to have_current_path(root_path)
  end

  it 'toggles password visibility between masked and revealed (spec: Toggling visibility)' do
    visit new_user_session_path

    expect(find_field('Contraseña')[:type]).to eq('password')

    find('.form-field__toggle').click
    expect(find_field('Contraseña')[:type]).to eq('text')

    find('.form-field__toggle').click
    expect(find_field('Contraseña')[:type]).to eq('password')
  end

  it 'renders the Auth Card under both light and dark themes (spec: Theme Token Fidelity)' do
    visit new_user_session_path
    page.driver.browser.manage.add_cookie(name: 'theme', value: 'dark')
    visit new_user_session_path

    expect(page).to have_selector('html[data-theme="dark"]')
    expect(page).to have_selector('.auth-card')

    page.driver.browser.manage.add_cookie(name: 'theme', value: 'light')
    visit new_user_session_path

    expect(page).to have_selector('html[data-theme="light"]')
    expect(page).to have_selector('.auth-card')
  end
end
