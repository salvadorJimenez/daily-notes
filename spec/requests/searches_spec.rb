# frozen_string_literal: true

require 'rails_helper'

# notes-sidebar-improvements T10/S12: GET /search answers JSON
# `{"note_ids": [...], "short": true|false}` and the client filters the
# NOTAS tree in place from those ids (the dropdown Turbo Frame from T7 was
# removed). Matching itself stays server-side, scoped to current_user.notes:
# title AND the continuous document's text (continuous-editor T7a), plus
# the legacy block string values until the block discard step (T7e/S8)
# runs (see Note.matching and spec/models/note_spec.rb for the matrix).
RSpec.describe 'Searches', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  # The client's search controller fetches with `Accept: application/json`.
  def fetch_search(query)
    get search_path, params: { q: query }, headers: { 'Accept' => 'application/json' }
  end

  describe 'login required' do
    it 'answers the standard Devise 401 to signed-out JSON requests (no special handling)' do
      fetch_search('nota')

      expect(response).to have_http_status(:unauthorized)
      expect(response.body).not_to include('note_ids')
    end
  end

  describe 'GET /search (signed in)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:titled) { create(:note, folder: folder, title: 'Reporte trimestral') }
    let!(:by_content) { create(:note, folder: folder, title: 'Bitácora') }
    let!(:unrelated) { create(:note, folder: folder, title: 'Receta de lentejas') }

    before do
      post user_session_path, params: { user: { email: user.email, password: password } }
      by_content.blocks.create!(
        block_type: :paragraph, content: { 'text' => 'La palabra clave es sesamo tostado' }
      )
    end

    it 'answers JSON with the matching note ids' do
      fetch_search('trimestral')

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/json')
      expect(response.parsed_body).to eq('note_ids' => [titled.id], 'short' => false)
    end

    it 'answers {"note_ids": [], "short": true} and runs no search query for fewer than 2 characters' do
      queries = []
      subscribed = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] }

      ActiveSupport::Notifications.subscribed(subscribed, 'sql.active_record') do
        fetch_search(' t ')
      end

      expect(response.parsed_body).to eq('note_ids' => [], 'short' => true)
      expect(queries.grep(/ILIKE/i)).to be_empty
    end

    it 'matches by title' do
      fetch_search('trimestral')

      expect(response.parsed_body['note_ids']).to contain_exactly(titled.id)
    end

    it 'matches by block string content' do
      fetch_search('sesamo')

      expect(response.parsed_body['note_ids']).to contain_exactly(by_content.id)
    end

    it 'strips surrounding whitespace before matching' do
      fetch_search('  trimestral  ')

      expect(response.parsed_body['note_ids']).to contain_exactly(titled.id)
    end

    it 'never lists another user\'s notes' do
      other = User.create!(
        email: 'other-search@example.com',
        password: 'super-secret-1',
        password_confirmation: 'super-secret-1'
      )
      other_folder = create(:folder, user: other, name: 'Ajena')
      other_note = create(:note, folder: other_folder, title: 'Nota confidencial ajena')

      fetch_search('confidencial')

      expect(response.parsed_body['note_ids']).to eq([])
      expect(response.parsed_body['note_ids']).not_to include(other_note.id)
    end

    it 'caps results at the 200-note safety cap' do
      201.times { |n| create(:note, folder: folder, title: "Masiva nota #{n}") }

      fetch_search('masiva')

      expect(response.parsed_body['note_ids'].length).to eq(200)
    end

    it 'does not N+1 queries across matched notes (Bullet raises on regression)' do
      3.times { |n| create(:note, folder: folder, title: "N+1 nota #{n}") }

      expect { fetch_search('nota') }.not_to raise_error
    end

    # T7b/S7b defense in depth (kept): the embedded macOS web view delivers
    # arrow keys as private-use text (U+F700..U+F703); the server strips the
    # same non-text classes the client strips before the min-length check
    # and matching.
    it 'strips private-use/control characters and still finds the note' do
      create(:note, folder: folder, title: 'Nota 1')

      fetch_search("Nota 1\uF701")

      nota1 = folder.notes.find_by(title: 'Nota 1')
      expect(response.parsed_body['note_ids']).to contain_exactly(nota1.id)
    end

    it 'treats a query of only non-text characters as too short (short:true, no DB query)' do
      queries = []
      subscribed = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] }

      ActiveSupport::Notifications.subscribed(subscribed, 'sql.active_record') do
        fetch_search("\uF701\uF700")
      end

      expect(response.parsed_body).to eq('note_ids' => [], 'short' => true)
      expect(queries.grep(/ILIKE/i)).to be_empty
    end
  end
end
