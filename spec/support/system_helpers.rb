# frozen_string_literal: true

# Shared helpers for `type: :system` specs — extracted from 4 near-identical
# private `login_as` definitions in app_shell_spec.rb, note_editor_spec.rb,
# theme_toggle_spec.rb, and block_editor_spec.rb.
module SystemHelpers
  def login_as(user, password)
    visit new_user_session_path
    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'

    # WU4 (block CRUD) activated client-side Turbo Drive for the first time
    # (config/importmap.rb/app/javascript/application.js) — the login form
    # now submits asynchronously, so a `visit`/`find` issued immediately
    # after `click_button` can race ahead of the redirect. Waiting for a
    # post-login marker makes every subsequent step deterministic.
    expect(page).to have_content('NOTAS')
  end
end

RSpec.configure do |config|
  config.include SystemHelpers, type: :system
end
