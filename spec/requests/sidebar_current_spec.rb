# frozen_string_literal: true

require 'rails_helper'

# User request (odd/tasks/notes-sidebar-improvements.md, S9): the sidebar must
# highlight which note or board is currently open.
RSpec.describe 'Sidebar current item', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Abierta') }
  let!(:other_note) { create(:note, folder: folder, title: 'Otra') }
  let!(:board) { create(:board, user: user, name: 'Tablero A') }
  let!(:other_board) { create(:board, user: user, name: 'Tablero B') }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  # The anchor inside the sidebar row for a given path.
  def link_for(path)
    response.body[/<a [^>]*href="#{Regexp.escape(path)}"[^>]*>/]
  end

  def current?(path)
    link_for(path).to_s.include?('aria-current="page"')
  end

  it 'marks only the open note while viewing a note' do
    get note_path(note)

    expect(current?(note_path(note))).to be(true)
    expect(current?(note_path(other_note))).to be(false)
    expect(current?(board_path(board))).to be(false)
  end

  it 'marks only the open board while viewing a board' do
    get board_path(board)

    expect(current?(board_path(board))).to be(true)
    expect(current?(board_path(other_board))).to be(false)
    expect(current?(note_path(note))).to be(false)
  end

  it 'marks nothing on the home page' do
    get root_path

    expect(current?(note_path(note))).to be(false)
    expect(current?(board_path(board))).to be(false)
  end

  it 'gives the current row a visible class as well as aria-current' do
    get note_path(note)

    expect(link_for(note_path(note))).to include('note__link--current')
    expect(link_for(note_path(other_note))).not_to include('note__link--current')
  end

  describe 'when the sidebar rows are re-rendered by a Turbo Stream' do
    let(:turbo_headers) do
      { 'Accept' => 'text/vnd.turbo-stream.html, text/html', 'Referer' => "http://www.example.com#{note_path(note)}" }
    end

    it 'keeps the highlight on the renamed note that is open' do
      patch note_path(note), params: { note: { title: 'Abierta renombrada' } }, headers: turbo_headers

      expect(current?(note_path(note))).to be(true)
    end

    it 'does not highlight a renamed note that is not the open one' do
      patch note_path(other_note), params: { note: { title: 'Otra renombrada' } }, headers: turbo_headers

      expect(current?(note_path(other_note))).to be(false)
    end

    it 'ignores a referer from another host' do
      patch note_path(note), params: { note: { title: 'Abierta de nuevo' } },
                             headers: turbo_headers.merge('Referer' => "http://evil.test#{note_path(note)}")

      expect(current?(note_path(note))).to be(false)
    end
  end
end
