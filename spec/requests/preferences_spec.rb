# frozen_string_literal: true

require 'rails_helper'

# notes-sidebar-improvements T5/S4: per-user preference endpoint backing the
# "No volver a preguntar" delete-confirmation opt-out (decision L3/L10: notes
# only, database-backed, re-enableable). Writes ONLY the whitelisted
# preference column for `current_user` — never another user's, and no other
# attribute — then redirects back so the server-rendered sidebar context
# menu reflects the new state.
RSpec.describe 'Preferences', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  # notes-sidebar-improvements T6/S6: the same endpoint now also whitelists
  # `notes_sort` (the sidebar's note sort order). Only that column joins the
  # whitelist — every other attribute stays ignored, and an INVALID value
  # must not be persisted (validation keeps it out; the controller answers
  # with the plain redirect back, no 500).
  describe 'PATCH /preference — notes_sort (T6/S6)' do
    it 'sets notes_sort for the current user' do
      expect do
        patch preference_path, params: { preference: { notes_sort: 'name_asc' } }
      end.to change { user.reload.notes_sort }.from('created_asc').to('name_asc')

      expect(response).to redirect_to(root_path)
    end

    it 'accepts each documented sort value' do
      %w[created_asc created_desc name_asc name_desc updated_desc].each do |value|
        patch preference_path, params: { preference: { notes_sort: value } }

        expect(user.reload.notes_sort).to eq(value)
      end
    end

    it 'rejects an invalid value without changing the preference (no 500)' do
      expect do
        patch preference_path, params: { preference: { notes_sort: 'newest' } }
      end.not_to(change { user.reload.notes_sort })

      expect(response).not_to have_http_status(:internal_server_error)
      expect(response).to be_redirect
    end

    it 'never touches another user\'s notes_sort (writes only current_user)' do
      other_user = create(:user, :confirmed)

      patch preference_path, params: { preference: { notes_sort: 'name_desc' } }

      expect(other_user.reload.notes_sort).to eq('created_asc')
      expect(user.reload.notes_sort).to eq('name_desc')
    end
  end

  # visual-improvements V3 (S3): the 4 new note display preferences join the
  # whitelist. JSON requests (the settings dialog's fetch) answer 204 on a
  # valid update and 422 on an invalid one WITHOUT persisting; HTML requests
  # keep the plain redirect behavior exactly.
  describe 'PATCH /preference — note display preferences (V3/S3)' do
    { note_font: %w[sans serif mono],
      note_text_size: %w[sm md lg xl],
      note_line_height: %w[compact normal roomy],
      note_width: %w[narrow normal wide full] }.each do |column, values|
      it "accepts each documented #{column} value over JSON" do
        values.each do |value|
          patch preference_path, params: { preference: { column => value } }, as: :json

          expect(response).to have_http_status(:no_content)
          expect(response.body).to be_empty
          expect(user.reload.public_send(column)).to eq(value)
        end
      end
    end

    it 'rejects an invalid value over JSON with 422 and does not persist it' do
      user.update!(note_font: 'sans')

      patch preference_path, params: { preference: { note_font: 'comic' } }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.note_font).to eq('sans')
    end

    it 'rejects an invalid value over HTML with the plain redirect, no 500, nothing persisted' do
      patch preference_path, params: { preference: { note_text_size: 'huge' } }

      expect(response).to be_redirect
      expect(response).not_to have_http_status(:internal_server_error)
      expect(user.reload.note_text_size).to eq('md')
    end

    it 'still only writes whitelisted columns (no attribute injection)' do
      original_email = user.email

      patch preference_path, params: { preference: { note_font: 'serif', email: 'hijacked@evil.test' } }

      expect(user.reload.note_font).to eq('serif')
      expect(user.reload.email).to eq(original_email)
    end

    it 'never touches another user\'s record (writes only current_user)' do
      other_user = create(:user, :confirmed)

      patch preference_path, params: { preference: { note_width: 'wide' } }, as: :json

      expect(other_user.reload.note_width).to eq('normal')
      expect(user.reload.note_width).to eq('wide')
    end
  end

  # boards-redesign B7 (S7): the board view switcher saves through the same
  # endpoint, and the board page renders the saved view on first paint.
  describe 'PATCH /preference — board_view (B7/S7)' do
    let(:board) { create(:board, user: user) }

    def rendered_view
      get board_path(board)
      page = response.parsed_body
      checked = page.css('.view-switcher[role="radiogroup"] input[type="radio"][checked]').pluck('value')
      [page.at_css('.board-view')['data-view'], checked]
    end

    it 'stores each documented value over JSON and renders it on the board' do
      expect(rendered_view).to eq(['cards', ['cards']])

      %w[list cards].each do |value|
        patch preference_path, params: { preference: { board_view: value } }, as: :json

        expect(response).to have_http_status(:no_content)
        expect(user.reload.board_view).to eq(value)
        expect(rendered_view).to eq([value, [value]])
      end
    end

    it 'rejects an unknown or null value over JSON with 422 and keeps the saved one' do
      user.update!(board_view: 'list')

      ['grid', '', nil].each do |value|
        patch preference_path, params: { preference: { board_view: value } }, as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(user.reload.board_view).to eq('list')
      end
    end

    it 'rejects an unknown value over HTML with the plain redirect, nothing persisted' do
      patch preference_path, params: { preference: { board_view: 'grid' } }

      expect(response).to redirect_to(root_path)
      expect(user.reload.board_view).to eq('cards')
    end

    it 'keeps the saved view across sessions and boards' do
      patch preference_path, params: { preference: { board_view: 'list' } }, as: :json
      delete destroy_user_session_path
      post user_session_path, params: { user: { email: user.email, password: password } }

      expect(rendered_view).to eq(['list', ['list']])
      get board_path(create(:board, user: user))
      expect(response.parsed_body.at_css('.board-view')['data-view']).to eq('list')
    end

    it 'writes only the current user' do
      other_user = create(:user, :confirmed)

      patch preference_path, params: { preference: { board_view: 'list' } }, as: :json

      expect(other_user.reload.board_view).to eq('cards')
      expect(user.reload.board_view).to eq('list')
    end
  end

  # T6/S6: `notes_sort` joined the whitelist, so the old
  # "only skip_note_delete_confirmation is writable" description is stale;
  # the inner assertions (skip_note_delete_confirmation writes, other
  # attributes still ignored) still hold unchanged.
  describe 'PATCH /preference (only whitelisted preference columns are writable)' do
    it 'sets skip_note_delete_confirmation for the current user' do
      expect do
        patch preference_path, params: { preference: { skip_note_delete_confirmation: '1' } }
      end.to change { user.reload.skip_note_delete_confirmation }.from(false).to(true)

      expect(response).to redirect_to(root_path)
    end

    it 'clears the preference again (re-enable path: "Pedir confirmación al eliminar")' do
      user.update!(skip_note_delete_confirmation: true)

      expect do
        patch preference_path, params: { preference: { skip_note_delete_confirmation: '0' } }
      end.to change { user.reload.skip_note_delete_confirmation }.from(true).to(false)
    end

    it 'redirects back to the referer when one is present (server-rendered sidebar refresh)' do
      patch preference_path,
            params: { preference: { skip_note_delete_confirmation: '1' } },
            headers: { 'Referer' => note_path(1) }

      expect(response).to redirect_to(note_path(1))
    end

    it 'ignores any other attribute (strong params: only the preference is whitelisted)' do
      original_email = user.email

      patch preference_path,
            params: { preference: { skip_note_delete_confirmation: '1', email: 'hijacked@evil.test',
                                    encrypted_password: 'Attacker123!', confirmed_at: Time.zone.now } }

      expect(user.reload.skip_note_delete_confirmation).to be(true)
      expect(user.reload.email).to eq(original_email)
      expect(user.valid_password?('Attacker123!')).to be(false)
    end

    it 'never touches another user\'s record (writes only current_user)' do
      other_user = create(:user, :confirmed)

      patch preference_path, params: { preference: { skip_note_delete_confirmation: '1' } }

      expect(other_user.reload.skip_note_delete_confirmation).to be(false)
      expect(user.reload.skip_note_delete_confirmation).to be(true)
    end

    it 'requires an authenticated session (redirects to sign in like every other endpoint)' do
      delete destroy_user_session_path

      patch preference_path, params: { preference: { skip_note_delete_confirmation: '1' } }

      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
