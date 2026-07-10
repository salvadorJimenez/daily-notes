# frozen_string_literal: true

require 'rails_helper'

# WU2 board-view (spec: board-view "Inline quick-add for task cards per
# column"). Covers `POST /columns/:id/tasks` (task 2.9) — name-only fast
# path, no modal (the full detail modal is WU3's `tasks#show`).
RSpec.describe 'Tasks', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:column) { board.columns.find_by(name: 'To Do') }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  describe 'POST /columns/:id/tasks' do
    it 'creates a name-only task with a blank description, appended at the end' do
      create(:task, column: column, name: 'Existing 1')
      create(:task, column: column, name: 'Existing 2')

      expect do
        post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }
      end.to change { column.tasks.count }.by(1)

      task = column.tasks.order(:position).last
      expect(task.name).to eq('Revisar PR')
      expect(task.description).to be_blank
      expect(task.position).to eq(2)
    end

    it "appends via turbo_stream into the column's task list" do
      post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include("target=\"column-#{column.id}-tasks\"")
      expect(response.body).to include('Revisar PR')
    end

    it 'falls back to "Sin título" when submitted with an empty name' do
      post column_tasks_path(column), params: { task: { name: '' } }

      expect(column.tasks.order(:position).last.name).to eq('Sin título')
    end
  end

  describe 'cross-user authorization' do
    let!(:other_board) { create(:board, name: 'Ajeno') }
    let!(:other_column) { other_board.columns.first }

    it "returns 404 creating a task on another user's column" do
      expect do
        post column_tasks_path(other_column), params: { task: { name: 'Hijacked' } }
      end.not_to(change { other_column.tasks.count })

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'concurrent create race (spec: design.md shared position race-retry, mirrors BlocksController)' do
    it 'retries once and succeeds instead of losing the write on ActiveRecord::RecordNotUnique' do
      # Mirrors the Block regression test in spec/requests/blocks_spec.rb — a
      # true two-connection race isn't reproducible deterministically here,
      # so stub `Task#save!` to raise `ActiveRecord::RecordNotUnique` on its
      # first call only, exercising `PositionRetryable`'s retry branch for
      # real.
      call_count = 0
      allow_any_instance_of(Task).to receive(:save!).and_wrap_original do |method|
        call_count += 1
        raise ActiveRecord::RecordNotUnique, 'stub: unique index violation on (column_id, position)' if call_count == 1

        method.call
      end

      expect do
        post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }
      end.to change { column.tasks.count }.by(1)

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(call_count).to eq(2)
    end

    it 'does not retry a second time and lets a repeated collision fall through to the write-failure rescue' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::RecordNotUnique, 'stub: unique index violation on (column_id, position)')
      allow(Log).to receive(:warn)

      expect do
        post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }
      end.not_to(change { column.tasks.count })

      expect(response).to redirect_to(board_path(column.board))
      expect(flash[:alert]).to be_present
    end
  end

  describe 'error handling on write failures (BLOCKER: no test coverage on the WriteFailureHandling rescue path)' do
    it 'redirects back to the board (not root_path) with an alert and logs when task creation fails at the DB level' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }

      expect(response).to redirect_to(board_path(column.board))
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end
  end
end
