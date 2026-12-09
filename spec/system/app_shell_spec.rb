# frozen_string_literal: true

require 'rails_helper'

# WU2 app-shell (spec: app-shell) — sidebar-middle reflow behavior. Uses a
# real browser (not :rack_test) because the reflow is driven entirely by
# CSS Grid `:has()`; only a JS-capable driver can compute actual box
# heights to prove the 50/50 split and the collapse-grows-sibling behavior.
RSpec.describe 'App shell sidebar', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def height_of(selector)
    page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().height")
  end

  def top_of(selector)
    page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().top")
  end

  def middle_of(selector)
    page.evaluate_script(
      "(() => { const r = document.querySelector(#{selector.to_json}).getBoundingClientRect(); " \
      'return r.top + r.height / 2 })()'
    )
  end

  def toggle_section(css_class)
    find(".sidebar-section.#{css_class} .sidebar-section__header").click
  end

  it 'gives NOTAS and TABLEROS an equal (50/50) share when both are expanded' do
    visit root_path

    notas_height = height_of('.sidebar-section.notas')
    tableros_height = height_of('.sidebar-section.tableros')

    expect(notas_height).to be_within(2).of(tableros_height)
  end

  # S2 (odd/tasks/notes-sidebar-improvements.md): NOTAS and TABLEROS keep fixed
  # slots. Collapsing one never moves the other (it used to fling a collapsed
  # TABLEROS to the bottom of the sidebar).
  it 'keeps each section header at a fixed position when the sections collapse' do
    visit root_path
    notas_top = top_of('.sidebar-section.notas .sidebar-section__header')
    tableros_top = top_of('.sidebar-section.tableros .sidebar-section__header')

    toggle_section('notas')
    expect(page).to have_selector('.sidebar-section.notas.collapsed')
    expect(top_of('.sidebar-section.notas .sidebar-section__header')).to be_within(1).of(notas_top)
    expect(top_of('.sidebar-section.tableros .sidebar-section__header')).to be_within(1).of(tableros_top)

    toggle_section('notas')
    toggle_section('tableros')
    expect(page).to have_selector('.sidebar-section.tableros.collapsed')
    expect(top_of('.sidebar-section.notas .sidebar-section__header')).to be_within(1).of(notas_top)
    expect(top_of('.sidebar-section.tableros .sidebar-section__header')).to be_within(1).of(tableros_top)
  end

  it 'keeps each add button level with its own header when both sections are collapsed' do
    visit root_path
    toggle_section('notas')
    toggle_section('tableros')

    %w[notas tableros].each do |section|
      header_middle = middle_of(".sidebar-section.#{section} .sidebar-section__header")
      add_middle = middle_of(".sidebar-section.#{section} .sidebar-section__add")

      expect(add_middle).to be_within(2).of(header_middle)
    end
  end

  it 'shrinks both sections to header-row height only when both are collapsed' do
    visit root_path

    toggle_section('notas')
    toggle_section('tableros')

    header_height = height_of('.sidebar-section.notas .sidebar-section__header')

    expect(height_of('.sidebar-section.notas')).to be_within(2).of(header_height)
    expect(height_of('.sidebar-section.tableros')).to be_within(2).of(header_height)
  end

  it 'toggles NOTAS and TABLEROS independently' do
    visit root_path

    toggle_section('notas')

    expect(page).to have_selector('.sidebar-section.notas.collapsed')
    expect(page).to have_no_selector('.sidebar-section.tableros.collapsed')
  end

  it 'scrolls NOTAS internally (not the page) when its folder list overflows its row' do
    folder = create(:folder, user: user, name: 'Carpeta larga')
    30.times { |n| create(:note, folder: folder, title: "Nota #{n}") }

    visit root_path
    find('.folder__header', text: 'Carpeta larga').click

    scroll_height = page.evaluate_script(
      "document.querySelector('.sidebar-section.notas').scrollHeight"
    )
    client_height = page.evaluate_script(
      "document.querySelector('.sidebar-section.notas').clientHeight"
    )

    expect(scroll_height).to be > client_height
    expect(page).to have_selector('.sidebar-section.tableros', visible: true)
  end
end
