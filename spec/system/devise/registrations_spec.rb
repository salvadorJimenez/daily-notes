# frozen_string_literal: true

require 'rails_helper'

# Registration stays closed by default (Users::RegistrationsController
# guard, unchanged by this PR) — these specs prove the *styled* Sign Up
# Auth Card renders correctly when reached directly, per spec Scenario
# "No sign-up link exposed": "directly visiting the sign-up path still
# renders the styled Sign Up Auth Card without altering the existing
# registration-closed guard." Flipping `config.x.registration_open` is the
# only way to exercise the view; the guard's closed-by-default behavior is
# already covered by spec/requests/users/registrations_spec.rb and is not
# touched here.
RSpec.describe 'devise/registrations/new (Sign Up screen)', type: :system do
  before { driven_by(:selenium_chrome_headless) }

  around do |example|
    original = Rails.application.config.x.registration_open
    Rails.application.config.x.registration_open = true
    begin
      example.run
    ensure
      Rails.application.config.x.registration_open = original
    end
  end

  it 'renders the Auth Card with the exact fields, copy, and only the login link back ' \
     '(spec: Sign Up renders correct fields)' do
    visit new_user_registration_path

    within('.auth-card') do
      expect(page).to have_content('Crear cuenta')
      expect(page).to have_field('Email')
      expect(page).to have_field('Contraseña')
      expect(page).to have_field('Confirmar contraseña')
      expect(page).to have_button('Crear cuenta')
      expect(page).to have_link('¿Ya tenés cuenta? Iniciar sesión')
      expect(page).to have_no_link('¿Olvidaste tu contraseña?')
      expect(page).to have_no_link('¿No recibiste las instrucciones de confirmación?')
    end
  end

  it 'shows an inline field error when the email is already taken' do
    existing = User.create!(email: 'taken@example.com', password: 'correct-horse-1',
                            password_confirmation: 'correct-horse-1').tap(&:confirm)

    visit new_user_registration_path
    fill_in 'Email', with: existing.email
    fill_in 'Contraseña', with: 'walk-in-secret-1'
    fill_in 'Confirmar contraseña', with: 'walk-in-secret-1'
    click_button 'Crear cuenta'

    within('.auth-card') do
      expect(page).to have_selector('[aria-invalid="true"]')
      expect(page).to have_selector('.form-field__error', text: /ya está en uso|already/i)
      expect(page).to have_no_selector('.error_messages')
    end
  end

  it 'shows an inline field error when the password confirmation does not match' do
    visit new_user_registration_path
    fill_in 'Email', with: 'walk-in@example.com'
    fill_in 'Contraseña', with: 'walk-in-secret-1'
    fill_in 'Confirmar contraseña', with: 'totally-different-1'
    click_button 'Crear cuenta'

    within('.auth-card') do
      expect(page).to have_selector('[aria-invalid="true"]')
      expect(page).to have_selector('.form-field__error', text: /no coincide|doesn't match/i)
    end
  end

  it 'clears the inline error on a valid resubmission after a failed attempt' do
    visit new_user_registration_path
    fill_in 'Email', with: 'retry@example.com'
    fill_in 'Contraseña', with: 'walk-in-secret-1'
    fill_in 'Confirmar contraseña', with: 'mismatched-1'
    click_button 'Crear cuenta'

    within('.auth-card') do
      expect(page).to have_selector('[aria-invalid="true"]')
      expect(page).to have_selector('.form-field__error')
    end

    # Devise does not re-populate password inputs after a failed submit
    # (correct security behavior) — a full page reload clears both fields,
    # so a real user must retype both, not just the one that failed.
    fill_in 'Contraseña', with: 'walk-in-secret-1'
    fill_in 'Confirmar contraseña', with: 'walk-in-secret-1'
    click_button 'Crear cuenta'

    expect(page).to have_no_selector('[aria-invalid="true"]')
    expect(page).to have_no_selector('.form-field__error')
    expect(page).to have_no_current_path(new_user_registration_path)
  end

  it 'toggles password visibility independently on Password and Confirm Password' do
    visit new_user_registration_path

    expect(find_field('Contraseña')[:type]).to eq('password')
    expect(find_field('Confirmar contraseña')[:type]).to eq('password')

    all('.form-field__toggle')[0].click
    expect(find_field('Contraseña')[:type]).to eq('text')
    expect(find_field('Confirmar contraseña')[:type]).to eq('password')

    all('.form-field__toggle')[1].click
    expect(find_field('Confirmar contraseña')[:type]).to eq('text')
  end

  it 'renders the Auth Card under both light and dark themes (spec: Theme Token Fidelity)' do
    visit new_user_registration_path
    page.driver.browser.manage.add_cookie(name: 'theme', value: 'dark')
    visit new_user_registration_path

    expect(page).to have_selector('html[data-theme="dark"]')
    expect(page).to have_selector('.auth-card')

    page.driver.browser.manage.add_cookie(name: 'theme', value: 'light')
    visit new_user_registration_path

    expect(page).to have_selector('html[data-theme="light"]')
    expect(page).to have_selector('.auth-card')
  end
end
