# frozen_string_literal: true

require 'rails_helper'

# S1: the flash stack must never be replayed from Turbo's page cache (an
# auto-dismissed notice would reappear when navigating back), so Turbo has to
# drop it before snapshotting.
RSpec.describe 'Flash stack markup', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'markup-user@example.com', password: password, password_confirmation: password).tap(&:confirm)
  end

  it 'marks the flash stack as turbo-temporary so it is not cached' do
    post user_session_path, params: { user: { email: user.email, password: 'wrong' } }

    expect(response.body).to match(/class="flash-stack"[^>]*data-turbo-temporary/)
  end
end
