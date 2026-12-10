# frozen_string_literal: true

require 'rails_helper'

# Evaluated with the note title JSON-interpolated at %s: true when that row
# sits fully inside its section's visible box (client area), i.e. a user can
# see it without scrolling.
ROW_IN_VIEW_JS = <<~JS
  (() => {
    const title = %s
    const link = [...document.querySelectorAll('.sidebar-section.notas .note__link')]
      .find((a) => a.textContent.trim() === title)
    if (!link) return null
    const row = link.getBoundingClientRect()
    const box = link.closest('.sidebar-section').getBoundingClientRect()
    return row.top >= box.top && row.bottom <= box.bottom
  })()
JS

# T9/S11 (odd/tasks/notes-sidebar-improvements.md): clicking a note is a Turbo
# Drive visit that swaps the whole body, so the server re-renders the sidebar
# from scratch — section scrollTops go back to 0, manually expanded folders
# collapse again and a collapsed NOTAS/TABLEROS section re-expands. The
# `sidebar-state` controller persists that state in sessionStorage (keyed per
# user) and restores it on every (re)connect, and finally keeps the open
# note's row (`aria-current="page"`, S9) inside its section's visible area.
# Real browser driver required: scroll positions and getBoundingClientRect
# visibility only exist in a rendered page.
RSpec.describe 'Sidebar keeps its state across navigations', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  # ~25 notes per folder so the NOTAS section overflows its slot even at a
  # tall viewport; titles are unique per folder so `find` stays unambiguous.
  let!(:folder_a) { create(:folder, user: user, name: 'Alfa') }
  let!(:folder_b) { create(:folder, user: user, name: 'Beta') }

  before do
    25.times do |n|
      create(:note, folder: folder_a, title: "Alfa nota #{n}")
      create(:note, folder: folder_b, title: "Beta nota #{n}")
    end

    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  # Fixed viewport so the NOTAS slot is a known, small height and the
  # overflow below is guaranteed.
  def use_viewport
    page.driver.browser.manage.window.resize_to(1200, 700)
  end

  def section_scroll(name)
    page.evaluate_script("document.querySelector('.sidebar-section.#{name}').scrollTop")
  end

  def scroll_section(name, value)
    page.evaluate_script("document.querySelector('.sidebar-section.#{name}').scrollTop = #{value}")
  end

  # True when the row for `title` sits fully inside its section's visible
  # box (client area), i.e. a user can see it without scrolling.
  def row_in_section_view?(title)
    page.evaluate_script(format(ROW_IN_VIEW_JS, title.to_json))
  end

  # The hidden inline-create row is also an `li.folder` (it is not collapsed),
  # but it is not a real folder and must never be remembered as one.
  it 'only remembers real folders as expanded, never the hidden create row' do
    use_viewport
    visit root_path
    find('.folder__header', text: 'Beta').click
    find('.note__link', text: 'Beta nota 3', exact_text: true).click
    expect(page).to have_selector('.note__link--current', text: 'Beta nota 3')

    stored = JSON.parse(page.evaluate_script("sessionStorage.getItem('dtl.sidebar.v1.#{user.id}')"))

    expect(stored['expandedFolders']).to eq(["folder_#{folder_b.id}"])
  end

  it 'restores the NOTAS scroll and the manually expanded folder after clicking a note' do
    use_viewport
    visit root_path

    # Manual expansion (no note is open on /, so every folder is collapsed).
    find('.folder__header', text: 'Beta').click
    expect(page).to have_selector('.note__link', text: 'Beta nota 0')

    scroll_section('notas', 120)
    # Click a note that stays fully in view at scrollTop 120 so Selenium
    # never scrolls it into view (which would change the saved value).
    expect(row_in_section_view?('Beta nota 3')).to be(true)
    find('.note__link', text: 'Beta nota 3', exact_text: true).click
    expect(page).to have_selector('.note__link--current', text: 'Beta nota 3')

    expect(section_scroll('notas')).to be_within(2).of(120)

    # The manually expanded folder survives the navigation (the open note's
    # own folder is a server concern — S5 — not what this asserts).
    row = find("#folder_#{folder_b.id}")
    expect(row['class']).not_to include('collapsed')
    expect(page).to have_selector('.note__link', text: 'Beta nota 24')
    expect(row).to have_css('span[data-collapse-target="chevronDown"]:not(.hidden)')
  end

  it 'keeps a manually collapsed TABLEROS section collapsed after navigating' do
    use_viewport
    visit root_path

    find('.folder__header', text: 'Beta').click
    find('.sidebar-section.tableros .sidebar-section__header').click
    expect(page).to have_selector('.sidebar-section.tableros.collapsed')

    find('.note__link', text: 'Beta nota 2', exact_text: true).click
    expect(page).to have_selector('.note__link--current', text: 'Beta nota 2', exact_text: true)

    expect(page).to have_selector('.sidebar-section.tableros.collapsed')
  end

  it 'scrolls a directly visited note into its section visible area' do
    use_viewport
    # Deep link: note 24 is the last of ~25 rendered rows, far below the
    # NOTAS slot's fold — the S5 server rule opens its folder, but nothing
    # scrolls the row into view by itself.
    visit note_path(folder_a.notes.find_by(title: 'Alfa nota 24'))
    expect(page).to have_selector('.note__link--current', text: 'Alfa nota 24', exact_text: true)

    expect(row_in_section_view?('Alfa nota 24')).to be(true)
  end

  it 'keeps the newly opened note visible after clicking another note near the bottom' do
    use_viewport
    # Open a deep note first: its row is scrolled into view, and the saved
    # scroll state therefore has the section near the bottom of its content.
    visit note_path(folder_a.notes.find_by(title: 'Alfa nota 24'))
    expect(page).to have_selector('.note__link--current', text: 'Alfa nota 24', exact_text: true)

    # 'Alfa nota 23' sits just above the current row, still in view —
    # Selenium clicks it without scrolling, so the saved scroll is what the
    # next page load must restore.
    find('.note__link', text: 'Alfa nota 23', exact_text: true).click
    expect(page).to have_selector('.note__link--current', text: 'Alfa nota 23', exact_text: true)

    expect(row_in_section_view?('Alfa nota 23')).to be(true)
  end
end
