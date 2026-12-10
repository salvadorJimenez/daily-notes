# frozen_string_literal: true

require 'rails_helper'

# T4/S5 (odd/tasks/notes-sidebar-improvements.md): after clicking a note in
# the sidebar (a full page visit to notes#show) the folder containing that
# note stays OPEN server-side — with the matching chevron state — while
# every other folder stays collapsed by default, and manual collapse/expand
# toggling keeps working afterwards. Real browser driver required: chevron
# visibility and the client-side toggle are real DOM/CSS interactions.
RSpec.describe "Sidebar keeps the current note's folder open", type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  let!(:current_folder) { create(:folder, user: user, name: 'Abierta') }
  let!(:note) { create(:note, folder: current_folder, title: 'Nota activa') }
  let!(:other_folder) { create(:folder, user: user, name: 'Cerrada') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  it "renders the current note's folder expanded with the down chevron visible" do
    visit note_path(note)

    row = find('.folder', text: 'Abierta')
    expect(row['class']).not_to include('collapsed')
    expect(row).to have_css('span[data-collapse-target="chevronDown"]:not(.hidden)')
    expect(row).to have_css('span[data-collapse-target="chevronRight"]', visible: :hidden)
    expect(row.find('span[data-collapse-target="chevronRight"]', visible: :hidden)['class']).to include('hidden')
  end

  it 'renders every other folder collapsed with the right chevron visible' do
    visit note_path(note)

    row = find('.folder', text: 'Cerrada')
    expect(row['class']).to include('collapsed')
    expect(row).to have_css('span[data-collapse-target="chevronRight"]:not(.hidden)')
    # The hidden chevron is display:none — default `have_css` only matches
    # visible elements, so hidden matches need `visible: :hidden`.
    expect(row).to have_css('span[data-collapse-target="chevronDown"]', visible: :hidden)
    expect(row.find('span[data-collapse-target="chevronDown"]', visible: :hidden)['class']).to include('hidden')
  end

  it 'still allows manual collapse/expand toggling after the visit' do
    visit note_path(note)

    find('.folder__header', text: 'Abierta').click
    expect(find('.folder', text: 'Abierta')['class']).to include('collapsed')
    expect(page).to have_no_selector('.note__link', text: 'Nota activa')

    find('.folder__header', text: 'Abierta').click
    expect(find('.folder', text: 'Abierta')['class']).not_to include('collapsed')
    expect(page).to have_selector('.note__link', text: 'Nota activa')
  end
end
