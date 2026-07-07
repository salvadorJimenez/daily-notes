# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Sessions', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'known@example.com', password: password, password_confirmation: password).tap(&:confirm)
  end

  describe 'POST /users/sign_in — successful login' do
    it 'authenticates the user and redirects to the authenticated root' do
      post user_session_path, params: { user: { email: user.email, password: password } }

      expect(response).to redirect_to(root_path)
    end
  end

  describe 'POST /users/sign_in — wrong password' do
    it 'does not authenticate and shows a generic invalid-credentials message' do
      post user_session_path, params: { user: { email: user.email, password: 'totally-wrong' } }

      expect(response.body).to include('Invalid email or password')
      get root_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'POST /users/sign_in — unknown email' do
    it 'fails with the same generic message as a wrong password' do
      post user_session_path, params: { user: { email: 'nobody@example.com', password: 'whatever-1' } }

      expect(response.body).to include('Invalid email or password')
      get root_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'Session persistence' do
    it 'stays authenticated across a subsequent request (page reload)' do
      post user_session_path, params: { user: { email: user.email, password: password } }

      get root_path

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'DELETE /users/sign_out — logout' do
    it 'clears the session so authenticated routes redirect to the login page' do
      post user_session_path, params: { user: { email: user.email, password: password } }
      delete destroy_user_session_path

      get root_path

      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
