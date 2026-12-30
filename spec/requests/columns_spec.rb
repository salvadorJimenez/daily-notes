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

    # target changed from `turbo_stream.before('add-column-affordance', ...)`
    # to `turbo_stream.append` into the sortable list target (drag-and-drop-
    # reorder WU3, spec: reorder-persistence). `add-column-affordance` moved
    # OUTSIDE `sortable_controller.js`'s `list` target (see
    # app/views/boards/show.html.erb) so it's never enumerated by
    # `currentIds()` — appending into the list keeps new columns visually
    # ahead of the affordance (still the last flex item in the row) without
    # ever making the affordance itself a sortable child.
    it 'appends via turbo_stream into the sortable list target, ahead of the "+ Agregar columna" affordance' do
      post board_columns_path(board), params: { column: { name: 'Review' } }

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('action="append"')
      expect(response.body).to include(%(target="board-#{board.id}-columns-list"))
      # data-loss-audit E2: the composer is left alone, so that the next name
      # typed meanwhile stays.
      expect(response.body).not_to include(%(target="add-column-affordance"))
      expect(response.body).to include('Review')
    end
  end

  # boards-redesign B10 (S10): the in-place column composer.
  describe 'POST /boards/:id/columns from the composer (B10)' do
    let(:turbo) { { Accept: 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' } }

    it 'saves a multiline name as a single line' do
      post board_columns_path(board), params: { column: { name: "En\r\nrevisión" } }, headers: turbo

      expect(board.columns.order(:position).last.name).to eq('En revisión')
    end

    it 'answers a write failure with 422 instead of redirecting' do
      allow_any_instance_of(Column).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')

      expect do
        post board_columns_path(board), params: { column: { name: 'Review' } }, headers: turbo
      end.not_to(change { board.columns.count })

      expect(response).to have_http_status(:unprocessable_content)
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

  # WU4 boards-crud (spec: boards-crud "Rename via Context Menu"). Covers
  # task 4.3 — the same inline-input pattern used by Folder/Note/Board.
  describe 'PATCH /columns/:id (spec: boards-crud "Renaming a column via context menu")' do
    let!(:column) { board.columns.find_by(name: 'To Do') }

    it "updates the column's name" do
      patch column_path(column), params: { column: { name: 'Backlog' } }

      expect(column.reload.name).to eq('Backlog')
      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('Backlog')
    end

    # data-loss-audit E3: what is half-typed in the column stays.
    it 'replaces only the header and its rename field, never the cards or the composer' do
      patch column_path(column), params: { column: { name: 'Backlog' } }

      targets = response.body.scan(/<turbo-stream action="(\w+)" target="([^"]+)"/)
      expect(targets).to eq([['replace', "header_column_#{column.id}"], ['replace', "rename_column_#{column.id}"]])
    end

    it 'falls back to "Sin título" when renamed with an empty name' do
      patch column_path(column), params: { column: { name: '' } }

      expect(column.reload.name).to eq('Sin título')
    end

    it 'renders the parts the inline-edit controller of the column switches between' do
      patch column_path(column), params: { column: { name: 'Backlog' } }

      expect(response.body).to include('data-inline-edit-target="display"', 'data-inline-edit-target="form"')
    end
  end

  # WU4 boards-crud (spec: boards-crud "Contents-aware delete confirmation
  # copy"). Covers task 4.7.
  describe 'GET /columns/:id/confirm_delete (spec: boards-crud "Contents-aware delete confirmation copy")' do
    context 'when the column is empty' do
      let!(:column) { board.columns.find_by(name: 'Done') }

      it 'renders the plain leaf-item copy' do
        get confirm_delete_column_path(column)

        expect(response.body).to include('Esta acción no se puede deshacer.')
      end

      it 'wraps the dialog in the delete-dialog turbo frame' do
        get confirm_delete_column_path(column)

        expect(response.body).to include('turbo-frame id="delete-dialog"')
      end
    end

    context 'when the column has 4 tasks' do
      let!(:column) { board.columns.find_by(name: 'To Do') }

      before { create_list(:task, 4, column: column) }

      it 'renders the cascade copy with the exact task count' do
        get confirm_delete_column_path(column)

        expect(response.body).to include('Esta acción también eliminará sus 4 tareas. No se puede deshacer.')
      end
    end
  end

  # WU4 boards-crud (spec: boards-crud "Confirmed delete cascades
  # correctly"). Covers task 4.9 — cascade is enforced by `dependent:
  # :destroy` at the model layer (PR1); no controller-level cascade code.
  describe 'DELETE /columns/:id (spec: boards-crud "Confirmed delete cascades correctly")' do
    let!(:column) { board.columns.find_by(name: 'To Do') }

    before { create_list(:task, 2, column: column) }

    it 'cascades: destroys the column and its tasks' do
      expect do
        delete column_path(column)
      end.to change(Column, :count).by(-1)
                                   .and change(Task, :count).by(-2)

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('action="remove"')
    end

    it 'does not affect the board or its other columns/tasks' do
      delete column_path(column)

      expect(Board.exists?(board.id)).to be(true)
      expect(board.columns.count).to eq(2)
    end
  end

  describe 'cancelling the delete dialog (spec: boards-crud "Cancelling the dialog leaves data untouched")' do
    let!(:column) { board.columns.find_by(name: 'To Do') }

    it 'leaves the column untouched when the confirm request is never sent' do
      expect { get confirm_delete_column_path(column) }.not_to change(Column, :count)
      expect(Column.exists?(column.id)).to be(true)
    end
  end

  describe 'error handling on write failures for column rename/delete' do
    let!(:column) { board.columns.find_by(name: 'To Do') }

    it 'redirects back to the board with an alert and logs when column rename fails at the DB level' do
      allow_any_instance_of(Column).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      patch column_path(column), params: { column: { name: 'Backlog' } }

      expect(response).to redirect_to(board_path(board))
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end

    it 'redirects back to the board with an alert and logs when column deletion fails at the DB level' do
      Bullet.raise = false
      allow_any_instance_of(Column).to receive(:destroy!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      delete column_path(column)

      expect(response).to redirect_to(board_path(board))
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
      expect(Column.exists?(column.id)).to be(true)
    ensure
      Bullet.raise = true
    end

    it 're-renders the delete-dialog frame in place with a non-2xx status when frame-scoped, instead of redirecting' do
      Bullet.raise = false
      allow_any_instance_of(Column).to receive(:destroy!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      delete column_path(column), headers: { 'Turbo-Frame' => 'delete-dialog' }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response).not_to be_redirect
      expect(response.body).to include('turbo-frame id="delete-dialog"')
      expect(Column.exists?(column.id)).to be(true)
    ensure
      Bullet.raise = true
    end
  end

  # WU3 column-reorder-ui (spec: column-reorder, reorder-persistence). Covers
  # tasks 3.1/3.3 — mirrors `spec/requests/blocks_spec.rb`'s
  # `PATCH /notes/:note_id/blocks/reorder` describe block exactly (same
  # `Positionable#reposition_scope!` primitive, same `WriteFailureHandling`-
  # consistent non-redirect failure contract).
  describe 'PATCH /boards/:board_id/columns/reorder (spec: column-reorder, reorder-persistence)' do
    let!(:todo) { board.columns.find_by(name: 'To Do') }
    let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
    let!(:done) { board.columns.find_by(name: 'Done') }

    context 'with a full reversed ordered_ids array' do
      it 'renumbers all columns to the given order and returns 200' do
        reversed_order = [done.id, in_progress.id, todo.id]

        patch reorder_board_columns_path(board), params: { ids: reversed_order }

        expect(response).to have_http_status(:ok)
        expect(reversed_order.map { |id| Column.find(id).position }).to eq([0, 1, 2])
      end
    end

    context 'cross-user and membership-guard failures (spec: reorder-persistence "A failed reorder gives ' \
            'visible user feedback, never silent")' do
      let!(:other_board) { create(:board, name: 'Ajeno') }
      let!(:other_column) { other_board.columns.first }

      it "returns 404 for another user's board, without redirecting" do
        patch reorder_board_columns_path(other_board), params: { ids: [other_column.id] }

        expect(response).to have_http_status(:not_found)
        expect(response).not_to be_redirect
      end

      it 'returns non-2xx for a crafted ids array missing siblings, without redirecting or changing positions' do
        patch reorder_board_columns_path(board), params: { ids: [todo.id, in_progress.id] } # missing 'done'

        expect(response).not_to be_successful
        expect(response).not_to be_redirect
        expect([todo, in_progress, done].map { |c| c.reload.position }).to eq([0, 1, 2])
      end

      it 'returns non-2xx for an ids array containing a foreign column id, without redirecting' do
        patch reorder_board_columns_path(board), params: { ids: [other_column.id, in_progress.id, done.id] }

        expect(response).not_to be_successful
        expect(response).not_to be_redirect
      end
    end
  end

  # WU4 boards-crud cross-user authorization sweep (task 4.11).
  describe 'cross-user authorization for boards-crud actions' do
    let!(:other_board) { create(:board, name: 'Ajeno') }
    let!(:other_column) { other_board.columns.first }

    it "returns 404 renaming another user's column" do
      patch column_path(other_column), params: { column: { name: 'Hijacked' } }

      expect(response).to have_http_status(:not_found)
      expect(other_column.reload.name).not_to eq('Hijacked')
    end

    it "returns 404 viewing another user's column delete confirmation" do
      get confirm_delete_column_path(other_column)

      expect(response).to have_http_status(:not_found)
    end

    it "returns 404 destroying another user's column, and does not destroy it" do
      expect do
        delete column_path(other_column)
      end.not_to change(Column, :count)

      expect(response).to have_http_status(:not_found)
    end
  end
end
