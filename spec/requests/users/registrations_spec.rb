# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Users::Registrations', type: :request do
  describe 'GET /users/sign_up' do
    it 'redirects away without rendering the sign-up form while registration is closed' do
      get new_user_registration_path

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'logs the rejected attempt' do
      allow(Log).to receive(:warn)

      get new_user_registration_path

      expect(Log).to have_received(:warn).with('sign-up attempt rejected: registration closed', ip: anything)
    end
  end

  describe 'POST /users/sign_up' do
    it 'does not create a new account while registration is closed' do
      expect do
        post user_registration_path, params: {
          user: {
            email: 'walk-in@example.com',
            password: 'walk-in-secret-1',
            password_confirmation: 'walk-in-secret-1'
          }
        }
      end.not_to change(User, :count)

      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
