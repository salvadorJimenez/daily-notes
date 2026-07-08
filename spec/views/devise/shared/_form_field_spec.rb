# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'devise/shared/_form_field', type: :view do
  let(:resource) { User.new(email: 'nope') }
  let(:form) { ActionView::Helpers::FormBuilder.new(:user, resource, view, {}) }

  it 'renders a labeled input with its leading icon' do
    render partial: 'devise/shared/form_field', locals: {
      form: form, attribute: :email, type: :email_field, icon: 'mail',
      label: 'Email', resource: resource, autocomplete: 'email'
    }

    expect(rendered).to include('<svg')
    expect(rendered).to include('Email')
    expect(rendered).to include('type="email"')
    expect(rendered).to include('id="user_email"')
  end

  it 'adds the error state, aria wiring, and inline message when the resource has an error on the attribute' do
    resource.errors.add(:email, 'no es válido')

    render partial: 'devise/shared/form_field', locals: {
      form: form, attribute: :email, type: :email_field, icon: 'mail',
      label: 'Email', resource: resource, autocomplete: 'email'
    }

    expect(rendered).to include('form-field--error')
    expect(rendered).to include('aria-invalid="true"')
    expect(rendered).to include('aria-describedby="email_error"')
    expect(rendered).to include('no es válido')
  end

  it 'renders no aria-invalid/aria-describedby or inline error when the attribute is error-free' do
    render partial: 'devise/shared/form_field', locals: {
      form: form, attribute: :email, type: :email_field, icon: 'mail',
      label: 'Email', resource: resource, autocomplete: 'email'
    }

    expect(rendered).not_to include('aria-invalid')
    expect(rendered).not_to include('aria-describedby')
    expect(rendered).not_to include('form-field__error"')
  end

  it 'renders both eye states when password_toggle is true' do
    render partial: 'devise/shared/form_field', locals: {
      form: form, attribute: :password, type: :password_field, icon: 'lock',
      label: 'Contraseña', resource: resource, autocomplete: 'new-password',
      password_toggle: true
    }

    expect(rendered).to include('form-field__toggle-icon--show')
    expect(rendered).to include('form-field__toggle-icon--hide')
  end

  it 'renders no toggle button when password_toggle is not set' do
    render partial: 'devise/shared/form_field', locals: {
      form: form, attribute: :email, type: :email_field, icon: 'mail',
      label: 'Email', resource: resource, autocomplete: 'email'
    }

    expect(rendered).not_to include('form-field__toggle')
  end
end
