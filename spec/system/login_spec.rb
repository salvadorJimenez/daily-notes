# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Login flow', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'system-user@example.com', password: password, password_confirmation: password).tap(&:confirm)
  end

  before { driven_by(:rack_test) }

  it 'logs in, lands on the authenticated root, and logs out again' do
    visit root_path
    expect(page).to have_current_path(new_user_session_path)

    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'

    expect(page).to have_current_path(root_path)
    expect(page).to have_content('Signed in successfully.')
    expect(page).to have_content('NOTAS')
    expect(page).to have_content('Selecciona una nota o un tablero')

    click_button 'Cerrar sesión'

    expect(page).to have_current_path(new_user_session_path)

    visit root_path
    expect(page).to have_current_path(new_user_session_path)
  end
end
