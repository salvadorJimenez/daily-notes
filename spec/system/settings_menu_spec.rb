# frozen_string_literal: true

require 'rails_helper'

# visual-improvements V3 (S3): the per-user settings popover in the sidebar
# footer (Tipografía / Tamaño de texto / Interlineado / Ancho del documento
# + the theme choice, Claro / Oscuro / Cálido since boards-redesign B13).
# Real browser driver
# (selenium_chrome_headless): choosing a radio must change the computed
# style of the OPEN note editor immediately (live data-note-* attributes on
# <html>), the choice must survive a full reload (server-rendered
# attributes), and the floating .theme-toggle must be gone for signed-in
# users while the in-menu choice still flips html[data-theme] + the cookie.
RSpec.describe 'Settings menu (visual-improvements V3)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Alfa') }
  let!(:note) { create(:note, folder: folder, title: 'Alfa nota 0') }

  before do
    driven_by(:selenium_chrome_headless)
    # Pin the browser's OS-level preference (like theme_toggle_spec.rb) so
    # the in-menu theme toggle starts from a known light state regardless
    # of the host machine's color scheme.
    page.driver.browser.execute_cdp(
      'Emulation.setEmulatedMedia',
      features: [{ name: 'prefers-color-scheme', value: 'light' }]
    )
    login_as(user, password)
  end

  def open_settings
    find('.sidebar-settings__trigger').click
    expect(page).to have_selector('.sidebar-settings__panel:not([hidden])')
  end

  def computed_style(selector, property)
    page.evaluate_script(
      "getComputedStyle(document.querySelector('#{selector}')).getPropertyValue('#{property}')"
    )
  end

  it 'opens the popover from the sidebar footer with the four groups and the theme control' do
    visit note_path(note)
    open_settings

    expect(page).to have_selector('.sidebar-settings__panel legend', text: 'Tipografía')
    expect(page).to have_selector('.sidebar-settings__panel legend', text: 'Tamaño de texto')
    expect(page).to have_selector('.sidebar-settings__panel legend', text: 'Interlineado')
    expect(page).to have_selector('.sidebar-settings__panel legend', text: 'Ancho del documento')
    expect(page).to have_selector('.sidebar-settings__panel legend', text: 'Tema')
  end

  it 'applies Tipografía to the open note editor immediately' do
    visit note_path(note)
    open_settings
    choose('note_font_mono')

    expect(computed_style('.note-editor', 'font-family')).to include('JetBrains Mono')
  end

  it 'applies Tamaño de texto to the open note editor immediately' do
    visit note_path(note)
    open_settings
    choose('note_text_size_lg')

    expect(computed_style('.note-editor__document .ProseMirror', 'font-size')).to eq('18px')
  end

  it 'applies Interlineado to the open note editor immediately' do
    visit note_path(note)
    open_settings
    choose('note_line_height_roomy')

    expect(computed_style('.note-editor__document .ProseMirror', 'line-height')).to eq('30.4px')
  end

  it 'applies Ancho del documento to the open note editor immediately' do
    visit note_path(note)
    open_settings
    choose('note_width_wide')

    expect(computed_style('.note-editor', 'max-width')).to eq('900px')
  end

  it 'survives a full reload (server-rendered data attributes + checked radio)' do
    visit note_path(note)
    open_settings
    choose('note_width_wide')

    # The live-apply PATCH is a fire-and-forget fetch; wait for it to land
    # (deadline loop that RAISES on timeout) before the reload exercises the
    # server-rendered attributes.
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    until user.reload.note_width == 'wide'
      deadline_passed = Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      raise 'PATCH /preference did not persist note_width within 5s' if deadline_passed

      sleep 0.05
    end

    visit note_path(note)

    expect(computed_style('.note-editor', 'max-width')).to eq('900px')

    open_settings
    expect(page).to have_checked_field('note_width_wide')
  end

  it 'keeps a serif/mono note on its own font while the global choice applies to sans notes' do
    note.update!(font_family: 'serif')

    visit note_path(note)
    open_settings
    choose('note_font_mono')

    expect(computed_style('.note-editor', 'font-family')).to include('Lora')
  end

  it 'flips html[data-theme] and writes the theme cookie from the in-menu choice' do
    visit note_path(note)
    open_settings

    expect(page).not_to have_selector('.theme-toggle')

    choose('Oscuro')

    expect(page).to have_selector('html[data-theme="dark"]', visible: :all)
    cookie = page.driver.browser.manage.all_cookies.find { |c| c[:name] == 'theme' }
    expect(cookie[:value]).to eq('dark')
  end
end
