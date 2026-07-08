# frozen_string_literal: true

require 'rails_helper'

# Covers config/initializers/warden_logging.rb — hooks fire at the Warden
# layer, underneath any controller, so a request spec against the real
# sign-in endpoint is the most faithful way to exercise them (a unit test
# would have to stub Warden itself, proving nothing about real wiring).
RSpec.describe 'Warden authentication logging', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'warden-logging@example.com', password: password,
                 password_confirmation: password).tap(&:confirm)
  end

  it 'logs successful authentication with the user id' do
    allow(Log).to receive(:info)

    post user_session_path, params: { user: { email: user.email, password: password } }

    expect(Log).to have_received(:info).with('user authenticated', user_id: user.id, scope: :user)
  end

  it 'logs failed authentication with the failure reason, no user id' do
    allow(Log).to receive(:warn)

    post user_session_path, params: { user: { email: user.email, password: 'wrong-password' } }

    expect(Log).to have_received(:warn).with('authentication failed', scope: :user, reason: anything)
  end
end
