# frozen_string_literal: true

# Warden hooks fire for every authentication attempt regardless of which
# controller triggered it (Devise's own SessionsController today, anything
# else that authenticates a user later) — cheaper and more future-proof
# than logging inside each controller action individually.
Warden::Manager.after_authentication do |user, _auth, opts|
  Log.info('user authenticated', user_id: user.id, scope: opts[:scope])
end

Warden::Manager.before_failure do |_env, opts|
  Log.warn('authentication failed', scope: opts[:scope], reason: opts[:message])
end
