# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'devise/passwords (Forgot/Reset Password screens)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'reset-me@example.com', password: password,
                 password_confirmation: password).tap(&:confirm)
  end

  before { driven_by(:selenium_chrome_headless) }

  describe 'devise/passwords/new (Forgot Password screen)' do
    it 'renders the Auth Card with the exact fields, copy, and only the login link back ' \
       '(spec: Forgot Password renders correct fields)' do
      visit new_user_password_path

      within('.auth-card') do
        expect(page).to have_content('¿Olvidaste tu contraseña?')
        expect(page).to have_content('Te enviaremos instrucciones para restablecerla.')
        expect(page).to have_field('Email')
        expect(page).to have_button('Enviar instrucciones')
        expect(page).to have_link('Iniciar sesión')
        expect(page).to have_no_link('¿No recibiste las instrucciones de confirmación?')
        expect(page).to have_no_link('Crear cuenta')
      end
    end

    it 'renders the Auth Card under both light and dark themes (spec: Theme Token Fidelity)' do
      visit new_user_password_path
      page.driver.browser.manage.add_cookie(name: 'theme', value: 'dark')
      visit new_user_password_path

      expect(page).to have_selector('html[data-theme="dark"]')
      expect(page).to have_selector('.auth-card')

      page.driver.browser.manage.add_cookie(name: 'theme', value: 'light')
      visit new_user_password_path

      expect(page).to have_selector('html[data-theme="light"]')
      expect(page).to have_selector('.auth-card')
    end
  end

  describe 'devise/passwords/edit (Reset Password screen)' do
    it 'renders the Auth Card with the exact fields, copy, and preserves the reset token ' \
       '(spec: Reset Password renders correct fields)' do
      token = user.send_reset_password_instructions
      visit edit_user_password_path(reset_password_token: token)

      within('.auth-card') do
        expect(page).to have_content('Restablecer contraseña')
        expect(page).to have_field('Nueva contraseña')
        expect(page).to have_field('Confirmar nueva contraseña')
        expect(page).to have_button('Cambiar contraseña')
        expect(page).to have_link('Iniciar sesión')
        expect(page).to have_no_link('¿No recibiste las instrucciones de confirmación?')
        expect(page).to have_no_link('Crear cuenta')
      end

      expect(page).to have_selector("input[type=hidden][name='user[reset_password_token]'][value='#{token}']",
                                    visible: :hidden)
    end

    it 'toggles password visibility independently on both password fields' do
      token = user.send_reset_password_instructions
      visit edit_user_password_path(reset_password_token: token)

      expect(find_field('Nueva contraseña')[:type]).to eq('password')
      expect(find_field('Confirmar nueva contraseña')[:type]).to eq('password')

      all('.form-field__toggle')[0].click
      expect(find_field('Nueva contraseña')[:type]).to eq('text')
      expect(find_field('Confirmar nueva contraseña')[:type]).to eq('password')
    end

    it 'actually resets the password with a valid token and new matching passwords' do
      token = user.send_reset_password_instructions
      visit edit_user_password_path(reset_password_token: token)

      fill_in 'Nueva contraseña', with: 'brand-new-secret-1'
      fill_in 'Confirmar nueva contraseña', with: 'brand-new-secret-1'
      click_button 'Cambiar contraseña'

      expect(page).to have_current_path(root_path)
    end

    it 'renders the Auth Card under both light and dark themes (spec: Theme Token Fidelity)' do
      token = user.send_reset_password_instructions
      visit edit_user_password_path(reset_password_token: token)

      page.driver.browser.manage.add_cookie(name: 'theme', value: 'dark')
      visit edit_user_password_path(reset_password_token: token)

      expect(page).to have_selector('html[data-theme="dark"]')
      expect(page).to have_selector('.auth-card')

      page.driver.browser.manage.add_cookie(name: 'theme', value: 'light')
      visit edit_user_password_path(reset_password_token: token)

      expect(page).to have_selector('html[data-theme="light"]')
      expect(page).to have_selector('.auth-card')
    end
  end
end
