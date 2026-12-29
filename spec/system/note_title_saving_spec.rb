# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md, B1-B4 and H3: the note's title is never lost or
# overwritten. Real browser: the leave flush, the order of the saves and the
# Turbo visit they must not cancel only exist in a rendered page.
RSpec.describe 'Note title saving', type: :system do
  include NoteDraftHelpers

  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan') }
  let!(:other_note) { create(:note, folder: folder, title: 'Otra nota') }
  let(:failed_status) { 'No se pudo guardar el título. Se reintentará al salir del campo o de la nota.' }
  let(:signed_out_status) do
    'Tu sesión terminó. El título se conserva en esta pestaña: inicia sesión de nuevo para guardarlo.'
  end
  let(:conflict_status) { 'La nota cambió en otro lugar y el título no se guardó. Cópialo y recarga la página.' }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def rename(title)
    find('h1.note-editor__title').click
    title_field.set(title)
  end

  def title_field
    find('.note-editor__title-input')
  end

  def leave_field
    title_field.send_keys(:tab)
  end

  def expect_heading(title)
    expect(page).to have_css('h1.note-editor__title', exact_text: title)
  end

  def expect_stored(title)
    wait_until("'#{title}' stored") { note.reload.title == title }
  end

  # The typed title is on screen, in whichever mode the title is in.
  def expect_title_on_screen(title)
    wait_until("'#{title}' on screen") do
      page.evaluate_script(<<~JS) == title
        (() => {
          const field = document.querySelector('.note-editor__title-input')
          return field.form.hidden ? document.querySelector('h1.note-editor__title').textContent : field.value
        })()
      JS
    end
  end

  def expect_title_error(text)
    expect(page).to have_css('.note-editor__title-status', exact_text: text)
  end

  def expect_no_title_error
    expect(page).to have_no_css('.note-editor__title-status')
  end

  def expect_sidebar_row(title)
    expect(page).to have_css("#note-link-#{note.id}", exact_text: title)
  end

  # The server takes `seconds` to start on the first note save only.
  def with_first_save_delayed(seconds, started, &)
    delay = lambda do |*, payload|
      next unless payload[:controller] == 'NotesController' && payload[:action] == 'update'

      started << payload[:params].dig('note', 'title')
      sleep seconds if started.one?
    end
    ActiveSupport::Notifications.subscribed(delay, 'start_processing.action_controller', &)
  end

  describe 'reload and tab close while typing (B1)' do
    it 'saves the title being typed when the page is reloaded' do
      visit note_path(note)
      rename('Plan nuevo')

      page.refresh

      expect_stored('Plan nuevo')
      expect_heading('Plan nuevo')
    end

    it 'shows the new title when the reloaded page is rendered before the save lands' do
      visit note_path(note)
      rename('Plan nuevo')

      with_slow_body_saves(2) do
        page.refresh

        expect_heading('Plan nuevo')
        expect_stored('Plan nuevo')
      end
    end

    it 'saves the title being typed when the tab is closed' do
      original = page.current_window
      tab = open_new_window
      switch_to_window(tab)
      visit note_path(note)
      rename('Plan nuevo')

      tab.close
      switch_to_window(original)

      expect_stored('Plan nuevo')
    end
  end

  describe 'two saves with the first one delayed (B2)' do
    it 'stores the latest title, after at most one save in flight' do
      visit note_path(note)
      started = []

      with_first_save_delayed(2, started) do
        rename('Uno')
        leave_field
        wait_until('the first save started') { started.one? }
        title_field.set('Uno Dos')
        leave_field
        sleep 1
        expect(started).to eq(['Uno'])

        wait_until('both saves') { started.size == 2 }
        sleep 1.5
      end

      expect(note.reload.title).to eq('Uno Dos')
      expect_heading('Uno Dos')
      expect_sidebar_row('Uno Dos')
    end

    it 'does not let the first answer replace what is being typed' do
      visit note_path(note)
      started = []

      with_first_save_delayed(2, started) do
        rename('Uno')
        leave_field
        wait_until('the first save started') { started.one? }
        title_field.set('Uno Dos')

        expect_sidebar_row('Uno')
        expect(title_field.value).to eq('Uno Dos')
      end

      leave_field
      expect_stored('Uno Dos')
    end

    it 'sends the queued title after leaving the note' do
      visit note_path(note)
      started = []

      with_first_save_delayed(2, started) do
        rename('Uno')
        leave_field
        wait_until('the first save started') { started.one? }
        title_field.set('Uno Dos')
        follow_note_link(other_note)

        expect_stored('Uno Dos')
      end
      expect_sidebar_row('Uno Dos')
    end
  end

  describe 'a save that fails (B3)' do
    def rename_with_failure(script)
      visit note_path(note)
      control_network
      net(script)
      rename('Plan nuevo')
      leave_field
    end

    def expect_unsaved_and_shown
      expect_title_error(failed_status)
      expect_title_on_screen('Plan nuevo')
      expect(note.reload.title).to eq('Plan')
    end

    def expect_kept_and_retried_on_blur
      expect_unsaved_and_shown
      net('offline = false')
      net('failSaves = 0')
      title_field.click
      leave_field

      expect_stored('Plan nuevo')
      expect_heading('Plan nuevo')
      expect_no_title_error
      expect_sidebar_row('Plan nuevo')
    end

    it 'keeps the title and says so after a network failure' do
      rename_with_failure('offline = true')

      expect_kept_and_retried_on_blur
    end

    it 'keeps the title and says so after a server error' do
      rename_with_failure('failSaves = 500')

      expect_kept_and_retried_on_blur
    end

    it 'keeps the title and says so after a refused save' do
      rename_with_failure('failSaves = 422')

      expect_kept_and_retried_on_blur
    end

    it 'shows the typed title, not the stored one, on coming back, and saves it on the next leave' do
      rename_with_failure('failSaves = 500')
      expect_title_error(failed_status)
      follow_note_link(other_note)

      follow_note_link_keeping_title('Plan nuevo')

      expect_heading('Plan nuevo')
      expect_title_error(failed_status)
      expect(note.reload.title).to eq('Plan')
      net('failSaves = 0')
      follow_note_link(other_note)
      expect_stored('Plan nuevo')
    end

    # The row in the sidebar still shows the stored title.
    def follow_note_link_keeping_title(title)
      click_link id: "note-link-#{note.id}"
      expect(page).to have_css('h1.note-editor__title', text: title)
    end

    it 'keeps the title of a save that failed on leaving, and saves it after Back' do
      visit note_path(note)
      control_network
      net('failSaves = 500')
      rename('Plan nuevo')
      follow_note_link(other_note)
      sleep 1 # the failed save has no visible result on the other note
      expect(note.reload.title).to eq('Plan')
      net("hold('save')")
      net('failSaves = 0')

      page.go_back

      expect_heading('Plan nuevo')
      net("release('save')")
      expect_stored('Plan nuevo')
      expect_no_title_error
    end

    it 'recovers and saves the title after a reload' do
      rename_with_failure('failSaves = 500')
      expect_title_error(failed_status)

      visit note_path(note)

      expect_heading('Plan nuevo')
      expect_stored('Plan nuevo')
    end

    it 'retries when the browser is back online' do
      rename_with_failure('offline = true')
      expect_title_error(failed_status)

      net('offline = false')
      page.execute_script("window.dispatchEvent(new Event('online'))")

      expect_stored('Plan nuevo')
      expect_heading('Plan nuevo')
    end

    it 'keeps a title sent with Enter that failed' do
      visit note_path(note)
      control_network
      net('failSaves = 500')
      rename('Plan nuevo')
      title_field.send_keys(:enter)

      expect_title_error(failed_status)
      expect_title_on_screen('Plan nuevo')
      net('failSaves = 0')
      title_field.send_keys(:enter)

      expect_stored('Plan nuevo')
      expect_heading('Plan nuevo')
    end

    it 'lets a later rename from the sidebar win over the unsaved title' do
      rename_with_failure('failSaves = 500')
      expect_title_error(failed_status)
      net('failSaves = 0')
      net('saves = 0')

      row = find("#note_#{note.id}")
      row.hover
      row.find('.context-menu__trigger').click
      row.find('.context-menu__option', text: 'Renombrar').click
      row.find('input[name="note[title]"]').set("Desde la barra\n")

      expect_heading('Desde la barra')
      sleep 1 # the unsaved title would have been sent again by now
      expect(note.reload.title).to eq('Desde la barra')
      expect_no_title_error
    end

    it 'lets a title written elsewhere win over the unsaved one' do
      rename_with_failure('failSaves = 500')
      expect_title_error(failed_status)
      note.update!(title: 'Desde otro equipo')

      visit note_path(note)

      expect_heading('Desde otro equipo')
      sleep 1
      expect(note.reload.title).to eq('Desde otro equipo')
    end
  end

  describe 'refocusing after a failure (B4)' do
    it 'sends the unsaved title on leaving the refocused field' do
      visit note_path(note)
      control_network
      net('failSaves = 500')
      rename('Plan nuevo')
      leave_field
      sleep 1 # the debounce and the failed answer

      net('failSaves = 0')
      title_field.click
      leave_field

      expect_stored('Plan nuevo')
    end
  end

  describe 'the signed-in session' do
    # The test environment turns CSRF protection off; production has it on.
    around do |example|
      original = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      example.run
    ensure
      ActionController::Base.allow_forgery_protection = original
    end

    def spoil_token
      page.execute_script("document.querySelector('meta[name=\"csrf-token\"]').content = 'stale'")
    end

    def expire_session
      page.driver.browser.manage.delete_all_cookies
    end

    def sign_in_from_login_page
      fill_in 'Email', with: user.email
      fill_in 'Contraseña', with: password
      click_button 'Iniciar sesión'
      expect(page).to have_content('NOTAS')
    end

    it 'saves with a fresh token when the old one is refused' do
      visit note_path(note)
      spoil_token
      rename('Plan nuevo')
      leave_field

      expect_stored('Plan nuevo')
      expect_heading('Plan nuevo')
      expect_no_title_error
    end

    it 'does not overwrite a title written elsewhere while its token was stale' do
      visit note_path(note)
      spoil_token
      note.update!(title: 'Desde otro equipo')
      rename('Plan nuevo')
      leave_field

      expect_title_error(conflict_status)
      title_field.click
      leave_field
      sleep 1
      expect(note.reload.title).to eq('Desde otro equipo')
      expect_title_on_screen('Plan nuevo')
    end

    it 'asks to sign in again when the session expired, and saves the title afterwards' do
      visit note_path(note)
      expire_session
      rename('Plan nuevo')
      leave_field

      expect_title_error(signed_out_status)
      expect_title_on_screen('Plan nuevo')
      expect(note.reload.title).to eq('Plan')
      click_link 'inicia sesión de nuevo'
      sign_in_from_login_page

      expect_heading('Plan nuevo')
      expect_stored('Plan nuevo')
    end

    it 'keeps no title after signing out' do
      visit note_path(note)
      control_network
      net('failSaves = 500')
      rename('Plan nuevo')
      leave_field
      expect_title_error(failed_status)
      expect(draft_keys).not_to be_empty

      click_button 'Cerrar sesión'
      expect(page).to have_button('Iniciar sesión')

      expect(draft_keys).to be_empty
      sign_in_from_login_page
      visit note_path(note)
      expect_heading('Plan')
    end
  end

  describe 'a navigation under way (H3)' do
    it 'is not cancelled by the title save' do
      visit note_path(note)
      control_network
      net("pagePath = '#{note_path(other_note)}'")
      net("hold('page')")
      net("hold('save')")
      rename('Plan nuevo')

      click_link other_note.title, id: "note-link-#{other_note.id}"
      wait_until('the save sent') { page.evaluate_script('window.__net.saves') == 1 }
      sleep 0.3 # a form submit would have cancelled the visit by now
      net("release('page')")

      expect(page).to have_css('h1.note-editor__title', exact_text: other_note.title)
      expect(page).to have_current_path(note_path(other_note))
      net("release('save')")
      expect_stored('Plan nuevo')
      expect_sidebar_row('Plan nuevo')
    end
  end

  describe 'a save answered after leaving the note' do
    it 'updates its sidebar row without highlighting it' do
      visit note_path(note)

      with_slow_body_saves(1.5) do
        rename('Plan nuevo')
        leave_field
        sleep 0.6 # the save left from this note's page
        follow_note_link(other_note)

        expect_sidebar_row('Plan nuevo')
      end

      expect(page).to have_css('.note__link--current', count: 1, exact_text: other_note.title)
      expect(page).to have_css('[aria-current="page"].note__link', count: 1)
    end
  end

  describe 'a save the server must not apply' do
    # The first title save stays in the network: its body is kept for later.
    def stall_first_save
      page.execute_script(<<~JS)
        const realFetch = window.fetch.bind(window)
        let stalled = false
        window.fetch = (input, options) => {
          if (stalled || options?.method !== 'PATCH') return realFetch(input, options)
          stalled = true
          localStorage.setItem('late', options.body)
          return new Promise(() => {})
        }
      JS
    end

    def deliver_stalled_save
      page.evaluate_async_script(<<~JS, note_path(note))
        const [path, done] = arguments
        const headers = { 'Accept': 'application/json', 'Content-Type': 'application/json' }
        fetch(path, { method: 'PATCH', headers, body: localStorage.getItem('late') }).then((r) => done(r.status))
      JS
    end

    it 'drops an older save that arrives after the one sent on closing the tab' do
      original = page.current_window
      tab = open_new_window
      switch_to_window(tab)
      visit note_path(note)
      stall_first_save
      rename('Uno')
      leave_field
      sleep 0.5 # past the debounce
      title_field.set('Uno Dos')
      tab.close
      switch_to_window(original)
      expect_stored('Uno Dos')

      expect(deliver_stalled_save).to eq(409)
      expect(note.reload.title).to eq('Uno Dos')
    end

    it 'does not retry over a title written elsewhere after the failure' do
      visit note_path(note)
      control_network
      net('failSaves = 500')
      rename('Plan nuevo')
      leave_field
      expect_title_error(failed_status)
      note.update!(title: 'Desde otro equipo')
      net('failSaves = 0')

      title_field.click
      leave_field

      expect_title_error(conflict_status)
      expect_title_on_screen('Plan nuevo')
      net('saves = 0')
      page.execute_script("window.dispatchEvent(new Event('online'))")
      sleep 0.5
      expect(page.evaluate_script('window.__net.saves')).to eq(0)
      expect(note.reload.title).to eq('Desde otro equipo')
    end

    it 'still saves a later edit when the answer of a committed save was lost' do
      visit note_path(note)
      control_network
      net('lose = true')
      rename('Uno')
      leave_field
      expect_title_error(failed_status)

      title_field.set('Uno Dos')
      leave_field

      expect_stored('Uno Dos')
      expect_no_title_error
    end
  end

  describe 'what stays as it was' do
    it 'saves with Enter, back in display mode, and updates the sidebar row' do
      visit note_path(note)
      rename('Plan nuevo')
      title_field.send_keys(:enter)

      expect_heading('Plan nuevo')
      expect_stored('Plan nuevo')
      expect_sidebar_row('Plan nuevo')
    end

    it 'leaves display mode on Enter without a change' do
      visit note_path(note)
      find('h1.note-editor__title').click
      title_field.send_keys(:enter)

      expect_heading('Plan')
      expect(note.reload.title).to eq('Plan')
    end

    it 'does not save a blank title sent with Enter' do
      visit note_path(note)
      rename('')
      title_field.send_keys(:enter)

      sleep 0.5
      expect(note.reload.title).to eq('Plan')
    end
  end
end
