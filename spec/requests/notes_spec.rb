# frozen_string_literal: true

require 'rails_helper'

# WU2 app-shell (spec: app-shell): GET / is the persistent sidebar shell's
# entry point. Real note content (notes#show) arrives in WU3 — this PR only
# covers the sidebar's NOTAS/TABLEROS rendering and the main panel's empty
# state.
RSpec.describe 'Notes', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  describe 'GET / with no folders (spec: Main panel shows an empty state with nothing selected)' do
    it 'renders an empty NOTAS section' do
      get root_path

      expect(response.body).to include('sidebar-section notas')
      expect(response.body).to include('NOTAS')
      expect(response.body).not_to include('folder__name')
    end

    it 'renders the centered main-panel empty state' do
      get root_path

      expect(response.body).to include('main-panel__empty')
      expect(response.body).to include('Selecciona una nota o un tablero')
    end
  end

  describe 'GET / — TABLEROS (spec: TABLEROS renders an empty placeholder)' do
    it 'shows the placeholder text with no error' do
      get root_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('No hay tableros todavía')
    end
  end

  describe 'GET / — NOTAS folder/note tree (spec: NOTAS renders the real Folder→Note tree)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note1) { create(:note, folder: folder, title: 'Nota uno') }
    let!(:note2) { create(:note, folder: folder, title: 'Nota dos') }

    it 'renders the folder name and its notes (eager-rendered; visibility is CSS/JS-only)' do
      get root_path

      expect(response.body).to include('Trabajo')
      expect(response.body).to include('Nota uno')
      expect(response.body).to include('Nota dos')
    end

    it 'renders the folder row collapsed by default' do
      get root_path

      expect(response.body).to match(/<li class="folder collapsed"[^>]*>[\s\S]*?Trabajo/)
    end

    it 'does not N+1 query notes across multiple folders (Bullet raises on regression)' do
      other_folder = create(:folder, user: user, name: 'Personal')
      create(:note, folder: other_folder, title: 'Otra nota')

      expect { get root_path }.not_to raise_error
    end
  end
end
