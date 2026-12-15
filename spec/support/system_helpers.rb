# frozen_string_literal: true

# Shared helpers for `type: :system` specs — extracted from near-identical
# private `login_as` definitions (app_shell_spec.rb, note_editor_spec.rb,
# theme_toggle_spec.rb and friends).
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

  # The platform's shortcut modifier as chromedriver reports it: Meta on
  # macOS, Control elsewhere. Sending BOTH Ctrl+z and Meta+z is not an
  # option (each platform binds only one, and a pair is two undo attempts),
  # and Meta alone does NOT undo on the Linux CI runner.
  def mod_key
    page.evaluate_script('/Mac|iPhone|iPad/.test(navigator.platform)') ? :meta : :control
  end

  # ProseMirror's history merges edits made within `newGroupDelay` (500 ms)
  # into ONE undo step. Specs that pin "one undo reverts exactly this edit"
  # wait this long first so a fast runner cannot merge the edit under test
  # with the previous one.
  HISTORY_GROUP_DELAY_SECONDS = 0.6

  def cross_history_group_delay
    sleep HISTORY_GROUP_DELAY_SECONDS
  end

  # True once the monotonic deadline has passed. Deadline checks in wait
  # helpers must run BETWEEN Selenium calls — Timeout.timeout would
  # interrupt an in-flight driver HTTP request mid-call and corrupt the
  # browser session for the rest of the run.
  def deadline_passed?(deadline)
    Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
  end
end

RSpec.configure do |config|
  config.include SystemHelpers, type: :system
end
