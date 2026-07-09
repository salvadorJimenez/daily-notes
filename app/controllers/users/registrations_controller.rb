# frozen_string_literal: true

module Users
  # Sign-up is wired end-to-end (model, route, controller, view) but stays
  # closed to the public: `new` and `create` redirect away unless
  # `config.x.registration_open` is explicitly flipped to `true`.
  class RegistrationsController < Devise::RegistrationsController
    # :new and :create are defined by Devise::RegistrationsController, not
    # lexically in this subclass — that's the whole point of overriding it.
    # rubocop:disable Rails/LexicallyScopedActionFilter
    before_action :ensure_registration_open!, only: %i[new create]
    # rubocop:enable Rails/LexicallyScopedActionFilter

    private

    def ensure_registration_open!
      return if Rails.application.config.x.registration_open

      Log.warn('sign-up attempt rejected: registration closed', ip: request.remote_ip)
      redirect_to new_user_session_path, alert: closed_registration_message
    end

    def closed_registration_message
      I18n.t('devise.registrations.closed', default: 'Sign-up is currently closed.')
    end
  end
end
