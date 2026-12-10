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

  # T7b/S7b: keyboard selection of results (the embedded macOS web view
  # delivers arrow keys as private-use text, so both real keys and those
  # code points must navigate). Two notes share the query 'compra' and
  # sort 'Compra dos' < 'Compra uno' (LOWER(title) ASC, id ASC).
  describe 'keyboard selection of results' do
    let!(:first) { create(:note, folder: folder, title: 'Compra dos') }
    let!(:second) { create(:note, folder: folder, title: 'Compra uno') }

    def input_element
      find('.sidebar-search__input')
    end

    def active_result(note)
      page.find("#search-result-#{note.id}")
    end

    def append_function_key(code_points)
      # The embedded macOS web view delivers arrows as TEXT (U+F700..U+F703
      # inside the input value), so the simulation appends them through the
      # input event instead of send_keys. Ruby's String#inspect emits
      # "\uF701"-style escapes, which are also valid JavaScript escapes.
      page.execute_script(
        "const input = document.querySelector('.sidebar-search__input');" \
        "input.value = input.value + #{code_points.inspect};" \
        "input.dispatchEvent(new Event('input', { bubbles: true }))"
      )
    end

    it 'activates results with the arrow keys and opens the active one with Enter' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector('[role="option"]', count: 2)

      input_element.send_keys(:arrow_down)
      expect(input_element[:'aria-activedescendant']).to eq("search-result-#{first.id}")
      expect(active_result(first)[:'aria-selected']).to eq('true')
      expect(active_result(first)[:class]).to include('search-result--active')
      expect(input_element[:'aria-expanded']).to eq('true')

      input_element.send_keys(:arrow_down)
      expect(active_result(second)[:'aria-selected']).to eq('true')
      expect(active_result(first)[:'aria-selected']).to eq('false')

      input_element.send_keys(:arrow_up)
      expect(active_result(first)[:'aria-selected']).to eq('true')

      input_element.send_keys(:enter)
      expect(page).to have_current_path(note_path(first))
    end

    # A debounced refetch can land while the user is already navigating (typing
    # "compra" fires several queries). When it returns the same notes, Turbo
    # still swaps in fresh option elements: the selection must survive it.
    it 'keeps the active result when an equivalent result set is reloaded' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector('[role="option"]', count: 2)

      input_element.send_keys(:arrow_down, :arrow_down)
      expect(active_result(second)[:'aria-selected']).to eq('true')

      page.execute_script(
        "window.staleOption = document.getElementById('search-result-#{second.id}');" \
        "document.querySelector('turbo-frame#search-results').src = '/search?q=COMPRA'"
      )
      Timeout.timeout(5) { sleep 0.05 until page.evaluate_script('!window.staleOption.isConnected') }
      sleep 0.3 # Turbo fires frame-load ~50 ms after swapping the frame contents

      expect(active_result(second)[:'aria-selected']).to eq('true')
      expect(active_result(second)[:class]).to include('search-result--active')
      expect(active_result(first)[:'aria-selected']).to eq('false')
      expect(input_element[:'aria-activedescendant']).to eq("search-result-#{second.id}")

      input_element.send_keys(:enter)
      expect(page).to have_current_path(note_path(second))
    end

    it 'opens the first result with Enter when nothing is active' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector('[role="option"]', count: 2)

      input_element.send_keys(:enter)

      expect(page).to have_current_path(note_path(first))
    end

    it 'strips macOS function-key characters from the query and navigates with them' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector('[role="option"]', count: 2)

      append_function_key("\uF701")

      expect(input_element.value).to eq('compra')
      expect(active_result(first)[:'aria-selected']).to eq('true')
      expect(input_element[:'aria-activedescendant']).to eq("search-result-#{first.id}")

      append_function_key("\uF700\uF702\uF703")

      expect(input_element.value).to eq('compra')
    end
  end
end
