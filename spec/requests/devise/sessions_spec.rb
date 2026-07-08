# frozen_string_literal: true

require 'rails_helper'

# Design decision (design.md #2): Devise's authentication failure (bad
# credentials) does NOT run resource validations, so `resource.errors` stays
# empty on that path — there is no field to attach an inline error to. The
# generic flash alert is the correct, structural surface for this case; the
# per-field/aria-invalid/aria-describedby wiring in `_form_field` only
# activates when Devise *does* populate `resource.errors` (e.g. validation
# failures on the screens authored in a later PR).
RSpec.describe 'devise/sessions/new (Log In screen)', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'known@example.com', password: password, password_confirmation: password).tap(&:confirm)
  end

  describe 'POST /users/sign_in with bad credentials' do
    it 're-renders the Login screen with a generic flash and no per-field error markup' do
      post user_session_path, params: { user: { email: user.email, password: 'totally-wrong' } }

      expect(response.body).to include('auth-card')
      expect(response.body).to include('flash flash-alert')
      expect(response.body).to include('Invalid email or password.')
      expect(response.body).not_to include('aria-invalid')
      expect(response.body).not_to include('aria-describedby')
      expect(response.body).not_to include('form-field__error')
    end
  end
end
