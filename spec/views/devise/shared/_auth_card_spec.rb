# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'devise/shared/_auth_card', type: :view do
  it 'renders the heading and yields the block content into the card body' do
    render layout: 'devise/shared/auth_card', locals: { heading: 'Iniciar sesión' } do
      '<p class="probe">field content</p>'.html_safe
    end

    expect(rendered).to include('Iniciar sesión')
    expect(rendered).to match(/class="auth-card"/)
    expect(rendered).to match(%r{<p class="probe">field content</p>})
  end

  it 'renders the subtitle when provided' do
    render layout: 'devise/shared/auth_card', locals: { heading: 'x', subtitle: 'Sub text' } do
      ''.html_safe
    end

    expect(rendered).to match(/class="auth-card__subtitle">Sub text/)
  end

  it 'omits the subtitle paragraph when not provided' do
    render layout: 'devise/shared/auth_card', locals: { heading: 'x' } do
      ''.html_safe
    end

    expect(rendered).not_to include('auth-card__subtitle')
  end
end
