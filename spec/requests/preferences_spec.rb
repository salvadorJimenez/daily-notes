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

  describe 'PATCH /preference (only skip_note_delete_confirmation is writable)' do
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
