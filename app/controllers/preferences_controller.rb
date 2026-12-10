# frozen_string_literal: true

# Per-user UI preferences (notes-sidebar-improvements T5/S4, decision
# L3/L10 "por usuario, solo notas, se puede reactivar"). A single `update`
# endpoint backed by `resource :preference, only: [:update]`. There is no
# Preference model on purpose — the only preference so far is a single
# column on `users` (`skip_note_delete_confirmation`, default false), so
# `current_user` IS the record. Strong params whitelist only that column:
# no other attribute, and never another user's record, is writable here.
#
# `authenticate_user!` in ApplicationController already redirects
# unauthenticated users to the sign-in form like every other controller.
#
# The response is a plain redirect (`redirect_back_or_to root_path`) for
# both HTML and Turbo Drive form submissions — Turbo Drive follows
# follows redirects natively, and the redirect target's full render
# re-renders the server-side sidebar, so the note row's context menu
# reflects the new preference without any JS.
class PreferencesController < ApplicationController
  def update
    current_user.update!(preference_params)

    redirect_back_or_to root_path
  end

  private

  def preference_params
    params.expect(preference: [:skip_note_delete_confirmation])
  end
end
