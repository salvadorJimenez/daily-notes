# frozen_string_literal: true

require 'rails_helper'

# WU2 board-view (spec: board-view "Add-column affordance appends a new
# column", boards-crud "Inline column creation"). Covers `POST
# /boards/:id/columns` (task 2.7).
RSpec.describe 'Columns', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  describe 'POST /boards/:id/columns' do
    it 'appends a new column at position max + 1' do
      expect do
        post board_columns_path(board), params: { column: { name: 'Review' } }
      end.to change { board.columns.count }.by(1)

      column = board.columns.order(:position).last
      expect(column.name).to eq('Review')
      expect(column.position).to eq(3) # 0, 1, 2 already seeded by Board#seed_default_columns
    end

    it 'falls back to "Sin título" when submitted with an empty name' do
      post board_columns_path(board), params: { column: { name: '' } }

      expect(board.columns.order(:position).last.name).to eq('Sin título')
    end

    it 'appends via turbo_stream, ahead of the "+ Agregar columna" affordance' do
      post board_columns_path(board), params: { column: { name: 'Review' } }

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('action="before"')
      expect(response.body).to include('target="add-column-affordance"')
      expect(response.body).to include('Review')
    end
  end

  describe 'cross-user authorization' do
    let!(:other_board) { create(:board, name: 'Ajeno') }

    it "returns 404 creating a column on another user's board" do
      expect do
        post board_columns_path(other_board), params: { column: { name: 'Hijacked' } }
      end.not_to(change { other_board.columns.count })

      expect(response).to have_http_status(:not_found)
    end
  end
end
