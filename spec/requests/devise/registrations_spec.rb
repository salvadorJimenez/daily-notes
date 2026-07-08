# frozen_string_literal: true

require 'rails_helper'

# Unlike the Login screen (spec/requests/devise/sessions_spec.rb), Devise's
# registration `create` action DOES run resource validations before
# re-rendering `:new` on failure — so `resource.errors` is populated here,
# and `_form_field`'s existing aria-invalid/aria-describedby/inline-error
# branch is a real, exercised path on this screen (design.md decision #2
# only rules this out for sessions#new's auth-failure path).
RSpec.describe 'devise/registrations/new (Sign Up screen)', type: :request do
  around do |example|
    original = Rails.application.config.x.registration_open
    Rails.application.config.x.registration_open = true
    begin
      example.run
    ensure
      Rails.application.config.x.registration_open = original
    end
  end

  describe 'POST /users with a taken email' do
    it 're-renders Sign Up with an inline field error and no top error summary' do
      User.create!(email: 'taken@example.com', password: 'correct-horse-1',
                   password_confirmation: 'correct-horse-1').tap(&:confirm)

      post user_registration_path, params: {
        user: { email: 'taken@example.com', password: 'walk-in-secret-1',
                password_confirmation: 'walk-in-secret-1' }
      }

      expect(response.body).to include('auth-card')
      expect(response.body).to include('aria-invalid')
      expect(response.body).to include('aria-describedby')
      expect(response.body).to include('form-field__error')
      expect(response.body).not_to include('error_explanation')
    end
  end

  describe 'POST /users with a mismatched password confirmation' do
    it 're-renders Sign Up with an inline field error and no top error summary' do
      post user_registration_path, params: {
        user: { email: 'walk-in@example.com', password: 'walk-in-secret-1',
                password_confirmation: 'totally-different-1' }
      }

      expect(response.body).to include('auth-card')
      expect(response.body).to include('aria-invalid')
      expect(response.body).to include('aria-describedby')
      expect(response.body).to include('form-field__error')
      expect(response.body).not_to include('error_explanation')
    end
  end
end
