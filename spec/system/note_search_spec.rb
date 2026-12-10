# frozen_string_literal: true

require 'rails_helper'

# notes-sidebar-improvements T7/S7: the sidebar search box (search Stimulus
# controller + "search-results" Turbo Frame). Real browser driver: the
# debounced src update, the frame fetch and the result navigation are all
# real DOM/JS interactions.
RSpec.describe 'Note search in the sidebar', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:titled) { create(:note, folder: folder, title: 'Plan trimestral') }
  let!(:by_content) { create(:note, folder: folder, title: 'Bitácora') }
  let!(:unrelated) { create(:note, folder: folder, title: 'Receta de lentejas') }
  let!(:content_block) do
    create(:block, note: by_content, content: { 'text' => 'La clave es el sesamo tostado' })
  end

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def type_query(query)
    find('.sidebar-search__input').set(query)
  end

  it 'shows matching results (title and content) with folder names' do
    visit root_path
    type_query('trimestral')

    expect(page).to have_selector('.search-results__panel', visible: true)
    within('.search-results__panel') do
      expect(page).to have_selector('.search-results__title', text: 'Plan trimestral')
      expect(page).to have_selector('.search-results__folder', text: 'Trabajo')
      expect(page).to have_no_selector('.search-results__snippet')
      expect(page).to have_no_selector('.search-results__title', text: 'Receta de lentejas')
    end

    type_query('sesamo')
    within('.search-results__panel') do
      expect(page).to have_selector('.search-results__title', text: 'Bitácora')
      expect(page).to have_selector('.search-results__snippet', text: 'sesamo')
    end
  end

  it 'ignores queries shorter than 2 characters (no results)' do
    visit root_path
    type_query('t')

    expect(page).to have_no_selector('.search-results__item')
  end

  it 'opens the note when clicking a result and the panel is gone on the new page' do
    visit root_path
    type_query('trimestral')

    click_on 'Plan trimestral'

    expect(page).to have_current_path(note_path(titled))
    expect(page).to have_no_selector('.search-results__panel', visible: true)
  end

  it 'clears the input and the results on Escape' do
    visit root_path
    type_query('trimestral')
    expect(page).to have_selector('.search-results__panel', visible: true)

    find('.sidebar-search__input').send_keys(:escape)

    expect(find('.sidebar-search__input').value).to eq('')
    expect(page).to have_no_selector('.search-results__item')
  end
end
