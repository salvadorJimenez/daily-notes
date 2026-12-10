# frozen_string_literal: true

# Per-user UI preferences (notes-sidebar-improvements T5/S4 + T6/S6,
# decisions L3/L10/L12). A single `update` endpoint backed by `resource
# :preference, only: [:update]`. There is no Preference model on purpose —
# the preferences so far are single columns on `users`
# (`skip_note_delete_confirmation` default false, `notes_sort` default
# "created_asc"), so `current_user` IS the record. Strong params whitelist
# ONLY those columns: no other attribute, and never another user's record,
# is writable here.
#
# `authenticate_user!` in ApplicationController already redirects
# unauthenticated users to the sign-in form like every other controller.
#
# The response is a plain redirect (`redirect_back_or_to root_path`) for
# both HTML and Turbo Drive form submissions — Turbo Drive follows
# redirects natively, and the redirect target's full render re-renders the
# server-side sidebar, so the note rows / sort menu reflect the new state
# without any JS. An INVALID value (e.g. an unknown `notes_sort`) fails
# the model's inclusion validation, is NOT persisted, and still answers
# with the plain redirect — no 500 (T6/S6).
class PreferencesController < ApplicationController
  def update
    current_user.update(preference_params)

    redirect_back_or_to root_path
  end

  private

  def preference_params
    params.expect(preference: %i[skip_note_delete_confirmation notes_sort])
  end
end
