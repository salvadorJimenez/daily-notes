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

  def login_as(user, password)
    visit new_user_session_path
    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'

    # WU4 (block CRUD) activated client-side Turbo Drive for the first time
    # (config/importmap.rb/app/javascript/application.js) — the login form
    # now submits asynchronously, so a `visit`/`find` issued immediately
    # after `click_button` can race ahead of the redirect. Waiting for a
    # post-login marker makes every subsequent step deterministic.
    expect(page).to have_content('NOTAS')
  end

  def height_of(selector)
    page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().height")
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

  it 'grows the still-expanded sibling past its prior 50% when the other section collapses' do
    visit root_path
    baseline_tableros_height = height_of('.sidebar-section.tableros')

    toggle_section('notas')

    expect(page).to have_selector('.sidebar-section.notas.collapsed')
    expect(height_of('.sidebar-section.tableros')).to be > baseline_tableros_height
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
