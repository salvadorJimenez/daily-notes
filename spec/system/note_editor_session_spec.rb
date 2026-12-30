# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md, A3: a stale CSRF token or an expired session
# never loses the note's text, and the copy kept in the browser for that does
# not survive signing out nor reach another user.
RSpec.describe 'Note text and the signed-in session', type: :system do
  include NoteDraftHelpers

  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let!(:other_note) { create(:note, folder: folder, title: 'Otra nota') }
  let(:signed_out_status) do
    'Tu sesión terminó. El texto se conserva en esta pestaña: inicia sesión de nuevo para guardarlo.'
  end

  # The test environment turns CSRF protection off; production has it on.
  around do |example|
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def expire_session
    page.driver.browser.manage.delete_all_cookies
  end

  def sign_in_from_login_page(account)
    fill_in 'Email', with: account.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'
    expect(page).to have_content('NOTAS')
  end

  def type_into_expired_session(text)
    open_note
    expire_session
    editor.send_keys(text)
    expect(page).to have_css('.note-editor__save-status--error', exact_text: signed_out_status)
  end

  def in_another_tab_sign_out
    within_window(open_new_window) do
      visit note_path(other_note)
      click_button 'Cerrar sesión'
      expect(page).to have_button('Iniciar sesión')
      yield if block_given?
    end
  end

  def leave_unsaved_draft(text)
    open_note
    control_network
    net('failSaves = 500')
    editor.send_keys(text)
    follow_note_link(other_note)
    expect(draft_keys).not_to be_empty
  end

  it 'saves with a fresh token after signing out and in again in another tab' do
    open_note
    editor.send_keys('hola')
    expect_status('Guardado')

    within_window(open_new_window) do
      visit note_path(other_note)
      click_button 'Cerrar sesión'
      expect(page).to have_button('Iniciar sesión')
      sign_in_from_login_page(user)
    end
    type_at_end(' mundo')

    wait_until('the text stored') { stored_text == 'hola mundo' }
    expect_status('Guardado')

    # This tab keeps a copy again.
    control_network
    net('failSaves = 500')
    type_at_end(' y más')
    follow_note_link(other_note)
    follow_note_link(note)
    expect_editor_text('hola mundo y más')
  end

  it 'does not resend over a newer version saved while its token was stale' do
    open_note
    editor.send_keys('hola')
    expect_status('Guardado')
    in_another_tab_sign_out do
      sign_in_from_login_page(user)
      open_note
      type_at_end(' desde otra')
      wait_until('the other tab save') { stored_text == 'hola desde otra' }
    end
    type_at_end(' mundo')
    expect(page).to have_css('.note-editor__conflict', text: 'Esta nota cambió en otro lugar.')
    follow_note_link(other_note)
    page.go_back
    expect(page).to have_css('.note-editor__conflict', text: 'Esta nota cambió en otro lugar.')
    expect_editor_text('hola mundo')
    expect(stored_text).to eq('hola desde otra')
  end

  it 'writes no copy back from an editor open during a sign-out in another tab' do
    open_note
    in_another_tab_sign_out
    editor.send_keys('hola')
    expect(page).to have_css('.note-editor__save-status--error', exact_text: signed_out_status)
    expect(draft_keys).to be_empty
  end

  it 'asks to sign in again when the session expired, and recovers the text afterwards' do
    type_into_expired_session('hola')

    click_link 'inicia sesión de nuevo'
    sign_in_from_login_page(user)

    # Devise returns to the note.
    expect(page).to have_current_path(note_path(note))
    expect_editor_text('hola')
    expect_status('Cambios sin guardar recuperados y guardados.')
    expect(stored_text).to eq('hola')
  end

  it 'asks to sign in again when the server answers 401' do
    ActionController::Base.allow_forgery_protection = false

    type_into_expired_session('hola')

    expect(stored_text).to eq('')
  end

  it 'saves by itself once the user signed in again in another tab and comes back' do
    type_into_expired_session('hola')

    within_window(open_new_window) do
      visit new_user_session_path
      sign_in_from_login_page(user)
    end
    page.execute_script("document.dispatchEvent(new Event('visibilitychange'))")

    wait_until('the text stored') { stored_text == 'hola' }
  end

  it 'never shows the kept text to another user' do
    stranger = create(:user, :confirmed, password: password, password_confirmation: password)
    type_into_expired_session('secreto')

    click_link 'inicia sesión de nuevo'
    fill_in 'Email', with: stranger.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'
    expect(page).to have_no_button('Iniciar sesión')
    visit root_path

    expect(page).to have_content(stranger.email)
    expect(draft_keys).to be_empty
  end

  it 'keeps nothing after signing out' do
    leave_unsaved_draft('hola')
    follow_note_link(note)
    expect_editor_text('hola')

    click_button 'Cerrar sesión'
    expect(page).to have_button('Iniciar sesión')

    expect(draft_keys).to be_empty
    sign_in_from_login_page(user)
    visit note_path(note)
    expect_editor_text('')
    expect(stored_text).to eq('')
  end

  it 'drops the kept text of a tab when the user signs out in another one' do
    leave_unsaved_draft('hola')

    within_window(open_new_window) do
      visit note_path(other_note)
      click_button 'Cerrar sesión'
      expect(page).to have_button('Iniciar sesión')
    end

    wait_until('the draft to be dropped') { draft_keys.empty? }
  end
end
