# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'devise/confirmations/new (Resend Confirmation screen)', type: :system do
  before { driven_by(:selenium_chrome_headless) }

  it 'renders the Auth Card with the exact fields, copy, and both links back ' \
     '(spec: Resend Confirmation renders correct fields)' do
    visit new_user_confirmation_path

    within('.auth-card') do
      expect(page).to have_content('Reenviar instrucciones de confirmación')
      expect(page).to have_content('Te reenviaremos el email para confirmar tu cuenta.')
      expect(page).to have_field('Email')
      expect(page).to have_button('Reenviar instrucciones')
      expect(page).to have_link('Iniciar sesión')
      expect(page).to have_link('¿Olvidaste tu contraseña?')
      expect(page).to have_no_link('Crear cuenta')
    end
  end

  it 'resends the confirmation instructions for an unconfirmed user' do
    User.create!(email: 'unconfirmed@example.com', password: 'correct-horse-1',
                 password_confirmation: 'correct-horse-1')

    visit new_user_confirmation_path
    fill_in 'Email', with: 'unconfirmed@example.com'
    click_button 'Reenviar instrucciones'

    expect(page).to have_selector('.flash.flash-notice')
  end

  it 'renders the Auth Card under both light and dark themes (spec: Theme Token Fidelity)' do
    visit new_user_confirmation_path
    page.driver.browser.manage.add_cookie(name: 'theme', value: 'dark')
    visit new_user_confirmation_path

    expect(page).to have_selector('html[data-theme="dark"]')
    expect(page).to have_selector('.auth-card')

    page.driver.browser.manage.add_cookie(name: 'theme', value: 'light')
    visit new_user_confirmation_path

    expect(page).to have_selector('html[data-theme="light"]')
    expect(page).to have_selector('.auth-card')
  end
end
