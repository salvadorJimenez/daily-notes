# frozen_string_literal: true

require 'rails_helper'

# S1 (odd/tasks/notes-sidebar-improvements.md): flash notifications disappear
# on their own after a few seconds. Needs a real browser: the dismissal is a
# CSS animation, which rack_test cannot run.
RSpec.describe 'Flash auto-dismiss', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'flash-user@example.com', password: password, password_confirmation: password).tap(&:confirm)
  end

  before { driven_by(:selenium_chrome_headless) }

  it 'shows the notice and then hides it by itself, without leaving the page' do
    visit new_user_session_path
    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'

    expect(page).to have_css('.flash-notice', text: 'Signed in successfully.', wait: 5)
    expect(page).to have_no_css('.flash-notice', wait: 9)
    expect(page).to have_content('NOTAS')
  end

  it 'keeps an error visible longer than a notice so it can be read' do
    visit new_user_session_path
    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: 'wrong-password'
    click_button 'Iniciar sesión'

    expect(page).to have_css('.flash-alert', text: 'Invalid email or password.', wait: 5)
    sleep 6
    expect(page).to have_css('.flash-alert')
    expect(page).to have_no_css('.flash-alert', wait: 6)
  end
end
