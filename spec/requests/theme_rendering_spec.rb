# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Theme rendering', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) do
    User.create!(email: 'themed@example.com', password: password, password_confirmation: password).tap(&:confirm)
  end

  before do
    post user_session_path, params: { user: { email: user.email, password: password } }
  end

  it 'renders data-theme="dark" on the html root when the theme cookie is dark' do
    cookies[:theme] = 'dark'

    get root_path

    expect(response.body).to match(/<html[^>]*data-theme="dark"[^>]*>/)
  end

  it 'renders data-theme="light" on the html root when the theme cookie is light' do
    cookies[:theme] = 'light'

    get root_path

    expect(response.body).to match(/<html[^>]*data-theme="light"[^>]*>/)
  end

  it 'renders no explicit dark/light theme value when the cookie is absent' do
    get root_path

    expect(response.body).not_to match(/data-theme="(dark|light)"/)
  end

  it 'renders no explicit dark/light theme value when the cookie holds a malformed value' do
    cookies[:theme] = 'blue'

    get root_path

    expect(response.body).not_to match(/data-theme="(dark|light)"/)
  end
end
