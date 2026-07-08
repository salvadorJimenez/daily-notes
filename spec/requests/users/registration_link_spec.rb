# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Sign-up affordance', type: :request do
  it 'renders no link, button, or affordance to the sign-up page on the login form' do
    get new_user_session_path

    expect(response.body).not_to include(new_user_registration_path)
    expect(response.body).not_to include('Sign up')
  end
end
