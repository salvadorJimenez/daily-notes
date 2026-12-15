# frozen_string_literal: true

require 'rails_helper'

# notes-sidebar-improvements T10/S12: the search box now filters the NOTAS
# tree IN PLACE — no dropdown. The `search` Stimulus controller fetches
# GET /search?q=... (JSON) for queries of 2+ characters and hides every note
# row/folder not in the returned id set; clearing (Escape, native clear
# button, deleting the text) restores the full tree. Real browser driver:
# the debounced fetch and the DOM visibility changes are all JS/CSS.
RSpec.describe 'Note search in the sidebar', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder_a) { create(:folder, user: user, name: 'Trabajo') }
  let!(:folder_b) { create(:folder, user: user, name: 'Personal') }
  let!(:plan) { create(:note, folder: folder_a, title: 'Plan trimestral') }
  let!(:bitacora) { create(:note, folder: folder_a, title: 'Bitácora') }
  let!(:receta) { create(:note, folder: folder_a, title: 'Receta de lentejas') }
  let!(:personal_note) { create(:note, folder: folder_b, title: 'Lista del mercado') }
  let!(:content_block) { create(:block, note: bitacora, content: { 'text' => 'La clave es el sesamo tostado' }) }
  let!(:board) { create(:board, user: user, name: 'Tablero general') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def type_query(query)
    find('.sidebar-search__input').set(query)
  end

  def input_element
    find('.sidebar-search__input')
  end

  # Waits for the manual fetch queue to reach `count` in-flight entries.
  # The deadline is checked BETWEEN Selenium calls (never with
  # Timeout.timeout: firing it mid-call interrupts an in-flight driver
  # request and corrupts the session) and a timeout RAISES with a clear
  # message.
  def wait_for_pending_fetches(count)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
    until page.evaluate_script('window.__pendingFetches.length') >= count
      raise "timed out waiting for #{count} pending fetch(es)" if deadline_passed?(deadline)

      sleep 0.05
    end
  end

  describe 'the sidebar search input' do
    # The embedded macOS web view shows its autocorrect/capitalization bubble
    # over the search; a search box must not be "corrected" (T7b, kept).
    # Text-only attributes are asserted via CSS attribute selectors (the
    # literal markup); Chrome reflects `autocorrect` as a boolean property,
    # so an attribute READ would return "false" instead of "off".
    it 'keeps the text-only combobox attributes wired to the tree' do
      visit root_path

      expect(page).to have_selector(
        '.sidebar-search__input[autocorrect="off"][autocapitalize="off"]' \
        '[spellcheck="false"][autocomplete="off"]'
      )

      input = input_element
      expect(input[:role]).to eq('combobox')
      expect(input[:'aria-autocomplete']).to eq('list')
      # aria-controls now points at the NOTAS tree (no results listbox anymore)
      expect(input[:'aria-controls']).to eq('folder-list')
      expect(input[:'aria-expanded']).to eq('false')
    end
  end

  describe 'in-place filtering' do
    it 'shows only matching notes: non-matching notes and folders without matches are hidden' do
      visit root_path
      type_query('trimestral')

      expect(page).to have_selector("#note_#{plan.id}:not(.search-hidden)")
      # Folder with a match is opened by the filter (and not hidden)...
      expect(page).to have_selector("#folder_#{folder_a.id}:not(.collapsed)")
      expect(page).to have_no_selector("#folder_#{folder_a.id}.search-hidden", visible: :all)
      # ...non-matching notes and the folder left without visible notes hide.
      expect(page).to have_selector("#note_#{receta.id}.search-hidden", visible: :hidden)
      expect(page).to have_selector("#folder_#{folder_b.id}.search-hidden", visible: :hidden)
      # "Sin resultados" is only for a filter with NO matches.
      expect(page).to have_selector('p.notes-search-empty[hidden]', visible: :hidden)
      # TABLEROS is never filtered.
      expect(page).to have_selector('.sidebar-section.tableros .note__link', text: 'Tablero general')

      type_query('sesamo')
      expect(page).to have_selector("#note_#{bitacora.id}:not(.search-hidden)")
      expect(page).to have_selector("#note_#{plan.id}.search-hidden", visible: :hidden)
    end

    it 'opens folders with matches and restores their previous collapsed state on Escape' do
      visit root_path
      find('.folder__header', text: 'Personal').click
      expect(page).to have_selector("#folder_#{folder_b.id}:not(.collapsed)")

      type_query('trimestral')
      expect(page).to have_selector("#note_#{plan.id}:not(.search-hidden)")
      # Trabajo was collapsed before the filter and is opened by it...
      expect(page).to have_selector("#folder_#{folder_a.id}:not(.collapsed)")

      input_element.send_keys(:escape)

      expect(input_element.value).to eq('')
      # Full tree restored: no row hidden, Trabajo collapsed again, the
      # manually opened Personal still open, empty-state line hidden.
      expect(page).to have_no_selector('.search-hidden', visible: :all)
      expect(page).to have_selector("#folder_#{folder_a.id}.collapsed")
      expect(page).to have_selector("#folder_#{folder_b.id}:not(.collapsed)")
      expect(page).to have_selector('p.notes-search-empty[hidden]', visible: :hidden)
    end

    it 'expands a collapsed NOTAS section during the filter and restores it' do
      visit root_path
      find('.sidebar-section.notas .sidebar-section__header').click
      expect(page).to have_selector('.sidebar-section.notas.collapsed')

      type_query('trimestral')
      expect(page).to have_selector('.sidebar-section.notas:not(.collapsed)')
      expect(page).to have_selector("#note_#{plan.id}:not(.search-hidden)")

      input_element.send_keys(:escape)

      expect(page).to have_selector('.sidebar-section.notas.collapsed')
      expect(page).to have_no_selector('.search-hidden', visible: :all)
    end

    it 'shows "Sin resultados" only while a filter with no matches is active' do
      visit root_path
      expect(page).to have_selector('p.notes-search-empty[hidden]', visible: :hidden)

      type_query('inexistentisimo')

      expect(page).to have_selector('.notes-search-empty', text: 'Sin resultados')
      expect(page).to have_selector('li.note.search-hidden', count: 4, visible: :hidden)
      expect(page).to have_selector('li.folder.search-hidden', count: 2, visible: :hidden)

      input_element.send_keys(:escape)

      expect(page).to have_selector('p.notes-search-empty[hidden]', visible: :hidden)
      expect(page).to have_no_selector('.search-hidden', visible: :all)
    end

    it 'ignores queries shorter than 2 characters (no filtering)' do
      visit root_path
      type_query('t')

      expect(page).to have_no_selector('.search-hidden', visible: :all)
      expect(page).to have_selector('p.notes-search-empty[hidden]', visible: :hidden)
    end
  end

  # T7b/S7b semantics kept, now over the tree: ArrowUp/ArrowDown move the
  # active highlight through the VISIBLE matching note links (wrapping),
  # Enter opens the active one — or the first when nothing is active.
  # Two notes share the query 'compra' and sort 'Compra dos' < 'Compra uno'
  # (LOWER(title) ASC, id ASC).
  describe 'keyboard navigation over the visible matches' do
    let!(:compra_dos) { create(:note, folder: folder_a, title: 'Compra dos') }
    let!(:compra_uno) { create(:note, folder: folder_a, title: 'Compra uno') }

    def active_link(note)
      page.find("#note-link-#{note.id}")
    end

    it 'activates matches with the arrow keys and opens the active one with Enter' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector("#note_#{compra_dos.id}:not(.search-hidden)")

      input_element.send_keys(:arrow_down)
      expect(input_element[:'aria-activedescendant']).to eq("note-link-#{compra_dos.id}")
      expect(active_link(compra_dos)[:class]).to include('search-result--active')
      expect(active_link(compra_dos)[:'data-search-active-link']).to eq('true')

      input_element.send_keys(:arrow_down)
      expect(active_link(compra_uno)[:'data-search-active-link']).to eq('true')
      expect(active_link(compra_dos)[:'data-search-active-link']).to be_nil

      input_element.send_keys(:arrow_up)
      expect(active_link(compra_dos)[:'data-search-active-link']).to eq('true')

      input_element.send_keys(:enter)
      expect(page).to have_current_path(note_path(compra_dos))
    end

    it 'opens the first match with Enter when nothing is active' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector("#note_#{compra_dos.id}:not(.search-hidden)")

      input_element.send_keys(:enter)

      expect(page).to have_current_path(note_path(compra_dos))
    end

    it 'does nothing with Enter when there are no matches' do
      visit root_path
      type_query('inexistentisimo')
      expect(page).to have_selector('.notes-search-empty', text: 'Sin resultados')

      input_element.send_keys(:enter)

      expect(page).to have_current_path(root_path)
    end

    it 'strips macOS function-key characters from the query and navigates with them' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector("#note_#{compra_dos.id}:not(.search-hidden)")

      # The embedded macOS web view delivers arrows as TEXT (U+F700..U+F703
      # inside the input value), so the simulation appends them through the
      # input event instead of send_keys. Ruby's String#inspect emits
      # "\uF701"-style escapes, which are also valid JavaScript escapes.
      append_function_key("\uF701")
      expect(input_element.value).to eq('compra')
      expect(active_link(compra_dos)[:'data-search-active-link']).to eq('true')

      append_function_key("\uF701")
      expect(active_link(compra_uno)[:'data-search-active-link']).to eq('true')

      # U+F700 acts as ArrowUp (wrapping back), U+F702/F703 are dropped.
      append_function_key("\uF700\uF702\uF703")
      expect(input_element.value).to eq('compra')
      expect(active_link(compra_dos)[:'data-search-active-link']).to eq('true')
    end
  end

  # A slower, older response must never overwrite a newer one. Made
  # deterministic by replacing window.fetch with a manual queue so both
  # responses are resolved in a chosen order (older LAST).
  it 'a stale slower response does not overwrite a newer one' do
    visit root_path
    page.execute_script(<<~JS)
      window.__pendingFetches = [];
      window.fetch = (url, options) => new Promise((resolve, reject) => {
        window.__pendingFetches.push({ url: String(url), resolve, reject });
      });
    JS

    input_element.set('trimestral')
    wait_for_pending_fetches(1)
    input_element.set('cora')
    wait_for_pending_fetches(2)

    # Resolve the NEWER request first, then the stale one.
    page.execute_script(<<~JS, bitacora.id, plan.id)
      window.__pendingFetches[1].resolve(new Response(
        JSON.stringify({ note_ids: [arguments[0]], short: false }),
        { status: 200, headers: { 'Content-Type': 'application/json' } }));
      window.__pendingFetches[0].resolve(new Response(
        JSON.stringify({ note_ids: [arguments[1]], short: false }),
        { status: 200, headers: { 'Content-Type': 'application/json' } }));
    JS

    # The filter reflects the NEWER response ('cora' -> Bitácora only)...
    expect(page).to have_selector("#note_#{bitacora.id}:not(.search-hidden)")
    expect(page).to have_selector("#note_#{plan.id}.search-hidden", visible: :hidden)
    # ...and the stale 'trimestral' response never flipped it.
    expect(page).to have_selector("#note_#{bitacora.id}:not(.search-hidden)")
  end

  # T10/S12 + T9 interplay: while data-search-active is set the sidebar
  # state must NOT be saved — the filtered view's scrollTop and the folders
  # force-opened by the search must not become the remembered state.
  it 'keeps the sessionStorage sidebar state unchanged while filtering' do
    visit root_path
    find('.folder__header', text: 'Personal').click
    # Persist the manual expansion exactly as a navigation would.
    page.execute_script("document.dispatchEvent(new Event('turbo:before-visit'))")
    before_value = page.evaluate_script("sessionStorage.getItem('dtl.sidebar.v1.#{user.id}')")
    expect(JSON.parse(before_value)['expandedFolders']).to eq(["folder_#{folder_b.id}"])

    type_query('trimestral')
    # Filter applied: the marker is set and Trabajo is force-opened.
    expect(page).to have_selector('.sidebar[data-search-active="true"]')
    expect(page).to have_selector("#folder_#{folder_a.id}:not(.collapsed)")

    page.execute_script("document.dispatchEvent(new Event('turbo:before-visit'))")
    after_value = page.evaluate_script("sessionStorage.getItem('dtl.sidebar.v1.#{user.id}')")

    expect(after_value).to eq(before_value)
  end

  # T12/S15: the search term persists across note navigations until the
  # user clears it explicitly (Escape, the native clear button, deleting
  # the text) or signs out — opening a match, reloading or navigating must
  # NOT reset it. The term lives in sessionStorage per user (same guarded
  # pattern as the sidebar state key) and is re-applied after every Turbo
  # render and full page load.
  describe 'the search term persists across navigations' do
    # Three notes match 'compra' so the filter has several rows to keep
    # listed and clickable after opening one of them.
    let!(:compra_dos) { create(:note, folder: folder_a, title: 'Compra dos') }
    let!(:compra_tres) { create(:note, folder: folder_a, title: 'Compra tres') }
    let!(:compra_uno) { create(:note, folder: folder_a, title: 'Compra uno') }

    def stored_term_key
      "dtl.sidebar-search.v1.#{user.id}"
    end

    def stored_term
      page.evaluate_script("sessionStorage.getItem('#{stored_term_key}')")
    end

    it 'keeps the term, the filter and the opened note after navigating' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector("#note_#{compra_dos.id}:not(.search-hidden)")
      expect(page).to have_selector("#note_#{compra_tres.id}:not(.search-hidden)")
      expect(page).to have_selector("#note_#{compra_uno.id}:not(.search-hidden)")

      find('.note__link', text: 'Compra uno', exact_text: true).click

      expect(page).to have_current_path(note_path(compra_uno))
      # The term is back in the input and the filter is applied again...
      expect(input_element.value).to eq('compra')
      expect(page).to have_selector("#note_#{compra_uno.id}:not(.search-hidden)")
      expect(page).to have_selector("#note_#{compra_dos.id}:not(.search-hidden)")
      expect(page).to have_selector("#note_#{compra_tres.id}:not(.search-hidden)")
      expect(page).to have_selector("#note_#{receta.id}.search-hidden", visible: :hidden)
      # ...the opened note keeps its S9 highlight, the other matches stay
      # visible and clickable, and opening one keeps everything working.
      expect(page).to have_selector('.note__link--current', text: 'Compra uno', exact_text: true)
      find('.note__link', text: 'Compra dos', exact_text: true).click
      expect(page).to have_current_path(note_path(compra_dos))
      expect(input_element.value).to eq('compra')
      expect(page).to have_selector("#note_#{compra_dos.id}:not(.search-hidden)")
      expect(page).to have_selector('.note__link--current', text: 'Compra dos', exact_text: true)
    end

    it 'clears the stored term on Escape and navigations stay unfiltered' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector("#note_#{compra_uno.id}:not(.search-hidden)")

      input_element.send_keys(:escape)

      expect(input_element.value).to eq('')
      expect(stored_term).to be_nil
      expect(page).to have_no_selector('.search-hidden', visible: :all)

      visit note_path(plan)

      expect(input_element.value).to eq('')
      expect(page).to have_no_selector('.search-hidden', visible: :all)
      expect(page).to have_selector('.note__link', text: 'Receta de lentejas')
    end

    it 'clears the stored term when the text goes below 2 characters' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector("#note_#{compra_uno.id}:not(.search-hidden)")

      input_element.set('c')

      expect(input_element.value).to eq('c')
      expect(stored_term).to be_nil
      expect(page).to have_no_selector('.search-hidden', visible: :all)
    end

    it 'does not survive a sign out: signing back in starts with an empty box' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector("#note_#{compra_uno.id}:not(.search-hidden)")

      find('.sidebar-user-row__logout').click
      expect(page).to have_content('Iniciar sesión')
      expect(stored_term).to be_nil

      # Sign back in, in the SAME tab/session.
      visit new_user_session_path
      fill_in 'Email', with: user.email
      fill_in 'Contraseña', with: password
      click_button 'Iniciar sesión'
      expect(page).to have_content('NOTAS')

      expect(input_element.value).to eq('')
      expect(page).to have_no_selector('.search-hidden', visible: :all)
      # No filter active: the full tree is in the DOM (folders render
      # collapsed again on a fresh login, so check the row, not visibility).
      expect(page).to have_selector("#note_#{receta.id}:not(.search-hidden)", visible: :hidden)
    end

    it 'stores the term under the current user id only' do
      visit root_path
      # sessionStorage survives across examples in this browser profile;
      # start clean so the key list is exactly this user's key.
      page.execute_script('sessionStorage.clear()')
      type_query('compra')
      expect(page).to have_selector("#note_#{compra_uno.id}:not(.search-hidden)")

      keys = page.evaluate_script("Object.keys(sessionStorage).filter((key) => key.startsWith('dtl.sidebar-search'))")
      expect(keys).to eq([stored_term_key])
      expect(stored_term).to eq('compra')
    end

    it 'keeps the term and the filter on a hard reload' do
      visit root_path
      type_query('compra')
      expect(page).to have_selector("#note_#{compra_uno.id}:not(.search-hidden)")

      page.refresh

      expect(input_element.value).to eq('compra')
      expect(page).to have_selector("#note_#{compra_uno.id}:not(.search-hidden)")
      expect(page).to have_selector("#note_#{compra_tres.id}:not(.search-hidden)")
      expect(page).to have_no_selector('.note__link', text: 'Receta de lentejas')
    end
  end

  # T10 kept the full tree + empty box after opening a match; T12/S15
  # replaces that rule (the term persists until explicitly cleared), so
  # this spec now asserts the persisted-filter behavior for its setup.
  it 'keeps the term and the filter after opening a match' do
    visit root_path
    type_query('trimestral')
    expect(page).to have_selector("#note_#{plan.id}:not(.search-hidden)")

    click_on 'Plan trimestral'

    expect(page).to have_current_path(note_path(plan))
    expect(input_element.value).to eq('trimestral')
    expect(page).to have_selector("#note_#{plan.id}:not(.search-hidden)")
    expect(page).to have_selector("#note_#{bitacora.id}.search-hidden", visible: :hidden)
  end

  def append_function_key(code_points)
    page.execute_script(
      "const input = document.querySelector('.sidebar-search__input');" \
      "input.value = input.value + #{code_points.inspect};" \
      "input.dispatchEvent(new Event('input', { bubbles: true }))"
    )
  end
end
