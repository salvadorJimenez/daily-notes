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
      doc = Nokogiri::HTML::Document.parse(response.body)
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

    it 'renders task cards in position order within their column' do
      to_do = board.columns.find_by(name: 'To Do')
      card_a = create(:task, column: to_do, name: 'Card A')
      card_b = create(:task, column: to_do, name: 'Card B')

      get board_path(board)

      expect(response.body.index(card_a.name)).to be < response.body.index(card_b.name)
    end

    it 'renders the "+ Agregar columna" affordance at the end of the row' do
      get board_path(board)

      expect(response.body).to include('Agregar columna')
      expect(response.body.index('Agregar columna')).to be > response.body.index('Done')
    end

    it 'does not N+1 query columns/tasks across the nested render (Bullet raises on regression)' do
      board.columns.each { |column| create_list(:task, 2, column: column) }

      expect { get board_path(board) }.not_to raise_error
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
end
