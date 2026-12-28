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

  # visual-improvements V3 (S3): the per-user note display preferences are
  # rendered server-side as `html[data-note-*]` attributes (with safe
  # defaults for signed-out visitors), so the preference survives reloads
  # and Turbo navigation with no client JS on first paint.
  describe 'note display data attributes (V3/S3)' do
    it 'renders the saved values as html data attributes for a signed-in user' do
      user.update!(note_font: 'serif', note_text_size: 'lg', note_line_height: 'roomy', note_width: 'wide')

      get root_path

      expect(response.body).to match(/<html[^>]*data-note-font="serif"/)
      expect(response.body).to match(/<html[^>]*data-note-size="lg"/)
      expect(response.body).to match(/<html[^>]*data-note-line-height="roomy"/)
      expect(response.body).to match(/<html[^>]*data-note-width="wide"/)
    end

    it 'renders the column defaults for a signed-in user who never chose anything' do
      get root_path

      expect(response.body).to match(/<html[^>]*data-note-font="sans"/)
      expect(response.body).to match(/<html[^>]*data-note-size="md"/)
      expect(response.body).to match(/<html[^>]*data-note-line-height="normal"/)
      expect(response.body).to match(/<html[^>]*data-note-width="normal"/)
    end

    it 'renders safe defaults for a signed-out visitor' do
      delete destroy_user_session_path

      get new_user_session_path

      expect(response.body).to match(/<html[^>]*data-note-font="sans"/)
      expect(response.body).to match(/<html[^>]*data-note-size="md"/)
      expect(response.body).to match(/<html[^>]*data-note-line-height="normal"/)
      expect(response.body).to match(/<html[^>]*data-note-width="normal"/)
    end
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

  # Boards-redesign B13 (S16): the warm theme is rendered on first paint, with
  # its intensity, also on signed-out pages.
  describe 'warm theme' do
    def html_tag = response.body[/<html[^>]*>/]

    it 'renders the theme and the chosen intensity' do
      cookies[:theme] = 'warm'
      cookies[:theme_intensity] = 'strong'

      get root_path

      expect(html_tag).to include('data-theme="warm"', 'data-theme-intensity="strong"')
    end

    it 'renders the medium intensity when none was chosen' do
      cookies[:theme] = 'warm'

      get root_path

      expect(html_tag).to include('data-theme="warm"', 'data-theme-intensity="medium"')
    end

    it 'falls back to medium for a malformed intensity' do
      cookies[:theme] = 'warm'
      cookies[:theme_intensity] = '"><script>'

      get root_path

      expect(response).to have_http_status(:ok)
      expect(html_tag).to include('data-theme-intensity="medium"')
      expect(response.body).not_to include('"><script>')
    end

    it 'applies to signed-out pages' do
      delete destroy_user_session_path
      cookies[:theme] = 'warm'
      cookies[:theme_intensity] = 'soft'

      get new_user_session_path

      expect(html_tag).to include('data-theme="warm"', 'data-theme-intensity="soft"')
    end

    it 'keeps no explicit theme without a theme cookie, whatever the intensity says' do
      cookies[:theme_intensity] = 'strong'

      get root_path

      expect(html_tag).to include('data-theme=""')
    end
  end
end
