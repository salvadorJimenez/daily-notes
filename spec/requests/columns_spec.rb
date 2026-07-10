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

  describe 'concurrent create race (spec: design.md shared position race-retry, mirrors BlocksController)' do
    it 'retries once and succeeds instead of losing the write on ActiveRecord::RecordNotUnique' do
      # Mirrors the Block regression test in spec/requests/blocks_spec.rb — a
      # true two-connection race isn't reproducible deterministically here,
      # so stub `Column#save!` to raise `ActiveRecord::RecordNotUnique` on
      # its first call only, exercising `PositionRetryable`'s retry branch
      # for real.
      call_count = 0
      allow_any_instance_of(Column).to receive(:save!).and_wrap_original do |method|
        call_count += 1
        raise ActiveRecord::RecordNotUnique, 'stub: unique index violation on (board_id, position)' if call_count == 1

        method.call
      end

      expect do
        post board_columns_path(board), params: { column: { name: 'Review' } }
      end.to change { board.columns.count }.by(1)

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(call_count).to eq(2)
    end

    it 'does not retry a second time and lets a repeated collision fall through to the write-failure rescue' do
      allow_any_instance_of(Column).to receive(:save!)
        .and_raise(ActiveRecord::RecordNotUnique, 'stub: unique index violation on (board_id, position)')
      allow(Log).to receive(:warn)

      expect do
        post board_columns_path(board), params: { column: { name: 'Review' } }
      end.not_to(change { board.columns.count })

      expect(response).to redirect_to(board_path(board))
      expect(flash[:alert]).to be_present
    end
  end

  describe 'error handling on write failures (BLOCKER: no test coverage on the WriteFailureHandling rescue path)' do
    it 'redirects back to the board, not root_path, with an alert and logs when column creation fails' do
      allow_any_instance_of(Column).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      post board_columns_path(board), params: { column: { name: 'Review' } }

      expect(response).to redirect_to(board_path(board))
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end
  end
end
