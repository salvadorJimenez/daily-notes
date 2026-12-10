# frozen_string_literal: true

require 'rails_helper'

# notes-sidebar-improvements T7/S7: GET /search backs the sidebar search box
# (Turbo Frame "search-results"). Server-side, scoped to current_user.notes,
# matching title AND block string values (see Note.matching and
# spec/models/note_spec.rb for the matching matrix).
RSpec.describe 'Searches', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  # Fetch as the sidebar's Turbo Frame does (Turbo-Frame header) so the
  # minimal layout renders and the assertions see only the frame contents.
  def fetch_search(query)
    get search_path, params: { q: query }, headers: { 'Turbo-Frame' => 'search-results' }
  end

  describe 'login required' do
    it 'redirects unauthenticated requests to the sign-in form' do
      get search_path, params: { q: 'nota' }

      expect(response).to redirect_to(new_user_session_path)
    end
  end

  # The embedded macOS web view shows its autocorrect/capitalization bubble
  # ("Not x") over the search results; a search box must not be "corrected".
  describe 'the sidebar search input' do
    it 'opts out of autocorrect, auto-capitalization and spellchecking' do
      post user_session_path, params: { user: { email: user.email, password: password } }
      get root_path

      input = response.body[/<input[^>]*sidebar-search__input[^>]*>/m]
      expect(input).to be_present
      expect(input).to include('autocorrect="off"')
      expect(input).to include('autocapitalize="off"')
      expect(input).to include('spellcheck="false"')
      expect(input).to include('autocomplete="off"')
    end
  end

  describe 'GET /search (signed in)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:titled) { create(:note, folder: folder, title: 'Reporte trimestral') }
    let!(:by_content) { create(:note, folder: folder, title: 'Bitácora') }

    before do
      post user_session_path, params: { user: { email: user.email, password: password } }
      by_content.blocks.create!(
        block_type: :paragraph, content: { 'text' => 'La palabra clave es sesamo tostado' }
      )
    end

    it 'renders the frame with a hint and runs no search query for fewer than 2 characters' do
      queries = []
      subscribed = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] }

      ActiveSupport::Notifications.subscribed(subscribed, 'sql.active_record') do
        fetch_search(' t ')
      end

      expect(response.body).to include('Escribe al menos 2 caracteres')
      expect(response.body).to include('turbo-frame id="search-results"')
      expect(queries.grep(/ILIKE/i)).to be_empty
    end

    it 'strips the query before searching' do
      fetch_search('  trimestral  ')

      expect(response.body).to include('Reporte trimestral')
    end

    it 'matches by title and shows the folder name (no snippet for title-only matches)' do
      fetch_search('trimestral')

      expect(response.body).to include('Reporte trimestral')
      expect(response.body).to include('Trabajo')
      expect(response.body).not_to include('search-results__snippet')
    end

    it 'matches by block content and shows a snippet around the match' do
      fetch_search('sesamo')

      expect(response.body).to include('Bitácora')
      expect(response.body).to include('search-results__snippet')
      expect(response.body).to include('sesamo')
    end

    it 'renders "Sin resultados" when nothing matches' do
      fetch_search('inexistentisimo')

      expect(response.body).to include('Sin resultados')
      expect(response.body).not_to include('search-results__link')
    end

    it 'never lists another user\'s notes' do
      other = User.create!(
        email: 'other-search@example.com',
        password: 'super-secret-1',
        password_confirmation: 'super-secret-1'
      )
      other_folder = create(:folder, user: other, name: 'Ajena')
      create(:note, folder: other_folder, title: 'Nota confidencial ajena')

      fetch_search('confidencial')

      expect(response.body).to include('Sin resultados')
      expect(response.body).not_to include('Nota confidencial ajena')
    end

    it 'caps results at 20' do
      25.times { |n| create(:note, folder: folder, title: "Masiva nota #{n}") }

      fetch_search('masiva')

      expect(response.body.scan('search-results__link').count).to eq(20)
    end

    it 'escapes HTML in titles and snippets' do
      create(:note, folder: folder, title: 'Seguro <b>&</b> nota')
      fetch_search('seguro')

      expect(response.body).to include('&lt;b&gt;')
      expect(response.body).not_to include('<b>')
      expect(response.body).not_to include('<script')
    end

    it 'escapes HTML inside content snippets' do
      by_content.blocks.create!(
        block_type: :paragraph, content: { 'text' => 'Cuadro <img src=x> roto' }
      )
      fetch_search('cuadro')

      expect(response.body).to include('search-results__snippet')
      expect(response.body).to include('&lt;img')
      expect(response.body).not_to include('<img')
    end

    it 'does not N+1 queries across matched notes (Bullet raises on regression)' do
      3.times { |n| create(:note, folder: folder, title: "N+1 nota #{n}") }

      expect { fetch_search('nota') }.not_to raise_error
    end

    # T7b/S7b defense in depth: the embedded macOS web view delivers arrow
    # keys as private-use text (U+F700..U+F703); the server strips the same
    # non-text classes the client strips before the min-length check and
    # matching.
    it 'strips private-use/control characters and still finds the note' do
      create(:note, folder: folder, title: 'Nota 1')

      fetch_search("Nota 1\uF701")

      expect(response.body).to include('Nota 1')
      expect(response.body).not_to include('Sin resultados')
    end

    it 'treats a query of only non-text characters as too short (hint, no DB query)' do
      queries = []
      subscribed = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] }

      ActiveSupport::Notifications.subscribed(subscribed, 'sql.active_record') do
        fetch_search("\uF701\uF700")
      end

      expect(response.body).to include('Escribe al menos 2 caracteres')
      expect(queries.grep(/ILIKE/i)).to be_empty
    end

    it 'renders the results as an accessible listbox of options' do
      fetch_search('trimestral')

      expect(response.body).to include('role="listbox"')
      expect(response.body).to include('id="search-results-list"')
      expect(response.body).to include(%(id="search-result-#{titled.id}"))
      expect(response.body).to include('role="option"')
      expect(response.body).to include('aria-selected="false"')
    end

    it 'still escapes titles inside the option markup' do
      create(:note, folder: folder, title: 'Segura <b>&</b> opción')

      fetch_search('segura')

      expect(response.body).to include('role="option"')
      expect(response.body).to include('&lt;b&gt;')
      expect(response.body).not_to include('<b>')
    end
  end
end
