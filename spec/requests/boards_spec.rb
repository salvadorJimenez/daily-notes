# frozen_string_literal: true

require 'rails_helper'

# WU2 board-view (spec: board-view, app-shell delta "TABLEROS renders the
# real Board list", boards-crud "Inline board creation" front-loaded here
# since a navigable TABLEROS list needs a way to create boards). Covers
# `POST /boards` (task 2.1), the sidebar TABLEROS list + `GET /boards/:id`
# kanban render (task 2.3), and the nested Board->Columns->Tasks N+1
# regression (task 2.5).
RSpec.describe 'Boards', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  describe 'POST /boards (spec: boards-crud "Inline board creation")' do
    it 'creates a board with the typed name, seeded with 3 starter columns, and appends via turbo_stream' do
      expect do
        post boards_path, params: { board: { name: 'Sprint 12' } }
      end.to change { user.boards.count }.by(1)

      board = user.boards.last
      expect(board.name).to eq('Sprint 12')
      expect(board.columns.order(:position).pluck(:name)).to eq(['To Do', 'In Progress', 'Done'])
      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('action="append"')
      expect(response.body).to include('target="board-list"')
      expect(response.body).to include('Sprint 12')
    end

    it 'falls back to "Tablero sin título" when submitted with an empty name' do
      post boards_path, params: { board: { name: '' } }

      expect(user.boards.last.name).to eq('Tablero sin título')
    end

    it 'renders the note-row-shaped markup (regression: sidebar row shape)' do
      post boards_path, params: { board: { name: 'Sprint 12' } }

      expect(response.body).to include('note__link')
    end
  end

  describe 'GET / — TABLEROS (spec: app-shell "TABLEROS shows the user\'s boards instead of a placeholder")' do
    it 'renders no placeholder text and an empty list with no boards' do
      get root_path

      expect(response.body).to include('sidebar-section tableros')
      expect(response.body).not_to include('No hay tableros todavía')
    end

    it "renders the user's boards, each link resolving to its own board" do
      board_a = create(:board, user: user, name: 'Sprint 12')
      board_b = create(:board, user: user, name: 'Personal')

      get root_path

      # A substring check on the CSS class and the name separately would
      # pass even if a board row's link pointed at the wrong board — parse
      # the markup and assert the specific `<a class="note__link"
      # href="...">` fragment resolves to each board's own `board_path`.
      doc = response.parsed_body
      link_a = doc.at_css("a.note__link[href='#{board_path(board_a)}']")
      link_b = doc.at_css("a.note__link[href='#{board_path(board_b)}']")

      expect(link_a&.text).to eq('Sprint 12')
      expect(link_b&.text).to eq('Personal')
    end

    it "renders the user's boards in position ascending order (spec: boards-data-model)" do
      board_a = create(:board, user: user, name: 'Alpha')
      board_b = create(:board, user: user, name: 'Beta')
      board_c = create(:board, user: user, name: 'Gamma')

      get root_path

      alpha_index = response.body.index(board_a.name)
      beta_index = response.body.index(board_b.name)
      gamma_index = response.body.index(board_c.name)

      expect(alpha_index).to be < beta_index
      expect(beta_index).to be < gamma_index
    end
  end

  describe 'GET /boards/:id (spec: board-view)' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it 'renders the columns left to right in position order' do
      get board_path(board)

      to_do_index = response.body.index('To Do')
      in_progress_index = response.body.index('In Progress')
      done_index = response.body.index('Done')

      expect(to_do_index).to be < in_progress_index
      expect(in_progress_index).to be < done_index
    end

    it 'renders each column header with its task count badge' do
      to_do = board.columns.find_by(name: 'To Do')
      create_list(:task, 3, column: to_do)

      get board_path(board)

      expect(response.body).to match(/To Do[\s\S]*?column__count">3</)
    end

    # boards-redesign B10 (mockup 04): the "+ Agregar columna" slot sits at the
    # end of the columns row, outside the sortable list. Its stable id is
    # ColumnsController#create's `turbo_stream.replace` target.
    it 'renders the "+ Agregar columna" slot after the sortable columns list, keeping its turbo target id' do
      get board_path(board)

      page = response.parsed_body
      list_id = "board-#{board.id}-columns-list"
      expect(page.css('.board-view__columns > *').pluck('id')).to eq([list_id, 'add-column-affordance'])
      expect(page.at_css('.board-view__header #add-column-affordance')).to be_nil
    end

    it 'renders task cards in position order within their column' do
      to_do = board.columns.find_by(name: 'To Do')
      card_a = create(:task, column: to_do, name: 'Card A')
      card_b = create(:task, column: to_do, name: 'Card B')

      get board_path(board)

      expect(response.body.index(card_a.name)).to be < response.body.index(card_b.name)
    end

    it 'does not N+1 query columns/tasks across the nested render (Bullet raises on regression)' do
      board.columns.each { |column| create_list(:task, 2, column: column) }

      expect { get board_path(board) }.not_to raise_error
    end

    it 'renders successfully when a board has been emptied of all its columns' do
      board.columns.destroy_all

      get board_path(board)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Agregar columna')
    end
  end

  # boards-redesign B12: every rename row (folder, note, board, column, card) is
  # rendered hidden on the board page, and the task dialog is loaded into it.
  describe 'GET /boards/:id ids (B12)' do
    it 'repeats no id across the page and the task dialog loaded into it' do
      board = create(:board, user: user, name: 'Sprint 12')
      create(:board, user: user, name: 'Otro')
      create_list(:folder, 2, user: user).each { |folder| create(:note, folder: folder) }
      tasks = create_list(:task, 2, column: board.columns.first)

      get board_path(board)
      ids = response.parsed_body.css('[id]').pluck('id')
      get task_path(tasks.first)
      # Only the task dialog is loaded into the board page's frame.
      ids += response.parsed_body.css('.task-detail-dialog [id]').pluck('id')

      expect(ids.tally.select { |_, count| count > 1 }.keys).to eq([])
    end
  end

  describe "GET /boards/:id for another user's board (spec: notes-data-model-style \"User-scoped data access\")" do
    let!(:other_board) { create(:board, name: 'Ajeno') }

    it "returns 404, not the other user's board" do
      get board_path(other_board)

      expect(response).to have_http_status(:not_found)
    end

    it 'logs the denied lookup' do
      allow(Log).to receive(:warn)

      get board_path(other_board)

      expect(Log).to have_received(:warn).with('record not found', message: anything, path: anything)
    end
  end

  describe 'error handling on write failures (BLOCKER: no rescue/observability on create!)' do
    it 'redirects with an alert and logs when board creation fails at the DB level' do
      allow_any_instance_of(Board).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      post boards_path, params: { board: { name: 'Otro' } }

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end
  end

  # WU4 boards-crud (spec: boards-crud "Rename via Context Menu"). Covers
  # task 4.1 — the same inline-input pattern used by Folder/Note rename.
  describe 'PATCH /boards/:id (spec: boards-crud "Renaming a board via context menu")' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it "updates the board's name" do
      patch board_path(board), params: { board: { name: 'Sprint 13' } }

      expect(board.reload.name).to eq('Sprint 13')
      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('Sprint 13')
    end

    it 'falls back to "Tablero sin título" when renamed with an empty name (before_validation fires on update too)' do
      patch board_path(board), params: { board: { name: '' } }

      expect(board.reload.name).to eq('Tablero sin título')
    end

    it 'renders the inline-edit-controlled row markup (mirrors Folder/Note/Column rename)' do
      patch board_path(board), params: { board: { name: 'Sprint 13' } }

      expect(response.body).to include('data-controller="inline-edit"')
    end
  end

  # WU4 boards-crud (spec: boards-crud "Contents-aware delete confirmation
  # copy"). Covers task 4.7 — a Board's cascade count is TASKS summed across
  # ALL its Columns (not column count), per spec.md's explicit confirmation
  # against design-brief.md §8.
  describe 'GET /boards/:id/confirm_delete (spec: boards-crud "Contents-aware delete confirmation copy")' do
    context 'when the board has no columns' do
      let!(:board) { create(:board, user: user, name: 'Vacío') }

      before { board.columns.destroy_all }

      it 'renders the plain leaf-item copy' do
        get confirm_delete_board_path(board)

        expect(response.body).to include('Esta acción no se puede deshacer.')
      end

      it 'wraps the dialog in the delete-dialog turbo frame' do
        get confirm_delete_board_path(board)

        expect(response.body).to include('turbo-frame id="delete-dialog"')
      end
    end

    context 'when the board has columns but no tasks' do
      let!(:board) { create(:board, user: user, name: 'Sprint 12') }

      it 'renders the plain leaf-item copy (0 tasks summed across columns)' do
        get confirm_delete_board_path(board)

        expect(response.body).to include('Esta acción no se puede deshacer.')
      end
    end

    context 'when the board has 2 columns containing 3 and 2 tasks respectively' do
      let!(:board) { create(:board, user: user, name: 'Sprint 12') }

      before do
        to_do = board.columns.find_by(name: 'To Do')
        in_progress = board.columns.find_by(name: 'In Progress')
        create_list(:task, 3, column: to_do)
        create_list(:task, 2, column: in_progress)
      end

      it 'renders the cascade copy with the TOTAL task count summed across columns, not the column count' do
        get confirm_delete_board_path(board)

        expect(response.body).to include('Esta acción también eliminará sus 5 tareas. No se puede deshacer.')
      end
    end
  end

  # WU4 boards-crud (spec: boards-crud "Confirmed delete cascades
  # correctly"). Covers task 4.9 — cascade is enforced by `dependent:
  # :destroy` at the model layer (PR1); no controller-level cascade code.
  describe 'DELETE /boards/:id (spec: boards-crud "Confirming board deletion removes its columns and tasks")' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    before do
      board.columns.each { |column| create_list(:task, 2, column: column) }
    end

    it 'cascades: destroys the board, its columns, and their tasks' do
      expect do
        delete board_path(board)
      end.to change(Board, :count).by(-1)
                                  .and change(Column, :count).by(-3)
                                                             .and change(Task, :count).by(-6)

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('action="remove"')
    end
  end

  describe 'cancelling the delete dialog (spec: boards-crud "Cancelling the dialog leaves data untouched")' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it 'leaves the board and its columns/tasks untouched when the confirm request is never sent' do
      expect { get confirm_delete_board_path(board) }.not_to change(Board, :count)
      expect(Board.exists?(board.id)).to be(true)
    end
  end

  describe 'error handling on write failures for board rename/delete' do
    let!(:board) { create(:board, user: user, name: 'Sprint 12') }

    it 'answers 422 to a turbo_stream rename that fails at the DB level, so the typed name stays' do
      allow_any_instance_of(Board).to receive(:update!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')

      patch board_path(board), params: { board: { name: 'Otro' } },
                               headers: { Accept: 'text/vnd.turbo-stream.html, text/html' }

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'redirects with an alert and logs when board rename fails at the DB level' do
      allow_any_instance_of(Board).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      patch board_path(board), params: { board: { name: 'Sprint 13' } }

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end

    it 'redirects with an alert and logs when board deletion fails at the DB level' do
      Bullet.raise = false
      allow_any_instance_of(Board).to receive(:destroy!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      delete board_path(board)

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
      expect(Board.exists?(board.id)).to be(true)
    ensure
      Bullet.raise = true
    end

    it 're-renders the delete-dialog frame in place with a non-2xx status when frame-scoped, instead of redirecting' do
      Bullet.raise = false
      allow_any_instance_of(Board).to receive(:destroy!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      delete board_path(board), headers: { 'Turbo-Frame' => 'delete-dialog' }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response).not_to be_redirect
      expect(response.body).to include('turbo-frame id="delete-dialog"')
      expect(Board.exists?(board.id)).to be(true)
    ensure
      Bullet.raise = true
    end
  end

  # WU4 boards-crud cross-user authorization sweep (spec: boards-data-model
  # "User-scoped data access"). `show` is already covered above; this covers
  # the new update/destroy/confirm_delete actions (task 4.11).
  describe 'cross-user authorization for boards-crud actions' do
    let!(:other_board) { create(:board, name: 'Ajeno') }

    it "returns 404 renaming another user's board" do
      patch board_path(other_board), params: { board: { name: 'Hijacked' } }

      expect(response).to have_http_status(:not_found)
      expect(other_board.reload.name).not_to eq('Hijacked')
    end

    it "returns 404 viewing another user's delete confirmation" do
      get confirm_delete_board_path(other_board)

      expect(response).to have_http_status(:not_found)
    end

    it "returns 404 destroying another user's board, and does not destroy it" do
      expect do
        delete board_path(other_board)
      end.not_to change(Board, :count)

      expect(response).to have_http_status(:not_found)
    end
  end
end
