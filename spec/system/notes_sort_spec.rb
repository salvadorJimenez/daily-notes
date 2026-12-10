# frozen_string_literal: true

require 'rails_helper'

# notes-sidebar-improvements T6/S6: a sort control in the NOTAS section
# header (a popover reusing the `popover` Stimulus controller and the
# context-menu styles) whose five options PATCH /preferences — the choice
# is remembered per user, so a reload keeps the saved order. Real browser
# driver: the popover open/close, the button_to form submit and the
# Turbo Drive redirect are all real DOM/JS interactions.
RSpec.describe 'Notes sort in the sidebar', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:zarza) { create(:note, folder: folder, title: 'Zarza') }
  let!(:angel) { create(:note, folder: folder, title: 'Ángel') }
  let!(:beta) { create(:note, folder: folder, title: 'beta') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def open_sort_menu
    find('.sidebar-section.notas .sidebar-section__sort .context-menu__trigger').click
    expect(page).to have_selector('.sidebar-section.notas .context-menu__panel', visible: true)
  end

  # The sidebar remembers expanded folders across reloads (T9), so only expand
  # the folder when it is still collapsed. Done in one atomic browser step: a
  # Turbo swap between a `find` and an attribute read leaves a stale element.
  def expand_trabajo_folder
    page.execute_script(
      "const folder = [...document.querySelectorAll('.folder')].find((el) => el.textContent.includes('Trabajo'));" \
      "if (folder && folder.classList.contains('collapsed')) folder.querySelector('.folder__header').click()"
    )
  end

  def note_titles
    expand_trabajo_folder
    all('.folder__body .note__link').map(&:text)
  end

  it 'keeps TABLEROS without a sort control (NOTAS header only)' do
    visit root_path

    expect(page).to have_no_selector('.sidebar-section.tableros .sidebar-section__sort')
  end

  it 'offers the five options in Spanish in the NOTAS header menu' do
    visit root_path
    open_sort_menu

    within('.sidebar-section.notas .context-menu__panel') do
      ['Más antiguas primero', 'Más recientes primero', 'Nombre (A-Z)',
       'Nombre (Z-A)', 'Última modificación'].each do |label|
        expect(page).to have_selector('.context-menu__option', text: label, visible: true)
      end
    end
  end

  it 'renders the panel and its options unclipped inside the section (overflow-y: auto)' do
    visit root_path
    open_sort_menu

    # The panel is position:fixed (CSS anchor positioning, sidebar.css) —
    # it escapes .sidebar-section's overflow-y: auto clip, so the invariant
    # is "fully visible in the viewport", not "inside the section rect".
    clipped = page.evaluate_script(<<~JS)
      (() => {
        const panel = document.querySelector('.sidebar-section.notas .context-menu__panel');
        const p = panel.getBoundingClientRect();
        return p.top < 0 || p.bottom > window.innerHeight || p.left < 0 || p.right > window.innerWidth;
      })()
    JS

    expect(clipped).to be(false)
  end

  it 'marks the saved option as current, defaulting to "Más antiguas primero"' do
    visit root_path
    open_sort_menu

    expect(page).to have_selector('.context-menu__option[aria-current="true"]',
                                  text: 'Más antiguas primero')

    click_button 'Nombre (A-Z)'
    # The PATCH redirects back and the server re-renders the sidebar with
    # the saved choice marked — waiting for that re-rendered marker (the
    # menu is closed after the redirect, so the option is hidden) also
    # rules out the submit/redirect race before reloading the user.
    expect(page).to have_selector('.context-menu__option[aria-current="true"]',
                                  text: 'Nombre (A-Z)', visible: :hidden)
    expect(user.reload.notes_sort).to eq('name_asc')
  end

  it 'reorders the notes with "Nombre (A-Z)" and persists the choice across reloads' do
    visit root_path
    expect(note_titles).to eq(%w[Zarza Ángel beta])

    open_sort_menu
    click_button 'Nombre (A-Z)'

    # The PATCH redirects back and the server re-renders the sidebar with
    # the saved choice marked. Waiting on that unique NEW-render marker
    # (the menu is closed after the redirect, so hidden) rules out the
    # Turbo page-replacement race before any further click.
    expect(page).to have_selector('.context-menu__option[aria-current="true"]',
                                  text: 'Nombre (A-Z)', visible: :hidden)
    expect(note_titles).to eq(%w[Ángel beta Zarza])

    visit root_path
    expect(note_titles).to eq(%w[Ángel beta Zarza])
  end
end
