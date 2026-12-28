# frozen_string_literal: true

# Per-user UI preferences (notes-sidebar-improvements T5/S4 + T6/S6,
# decisions L3/L10/L12; visual-improvements V3/S3, decision L8). A single
# `update` endpoint backed by `resource :preference, only: [:update]`.
# There is no Preference model on purpose — the preferences so far are
# single columns on `users` (`skip_note_delete_confirmation` default
# false, `notes_sort` default "created_asc", plus the V3 note display
# columns `note_font`/`note_text_size`/`note_line_height`/`note_width`, and
# the boards-redesign B7 `board_view` default "cards"),
# so `current_user` IS the record. Strong params whitelist ONLY those
# columns: no other attribute, and never another user's record, is
# writable here.
#
# `authenticate_user!` in ApplicationController already redirects
# unauthenticated users to the sign-in form like every other controller.
#
# HTML/Turbo Drive form submissions answer with a plain redirect
# (`redirect_back_or_to root_path`) — Turbo Drive follows redirects
# natively, and the redirect target's full render re-renders the
# server-side sidebar, so the note rows / sort menu reflect the new state
# without any JS. An INVALID value (e.g. an unknown `notes_sort`) fails
# the model's inclusion validation, is NOT persisted, and still answers
# with the plain redirect — no 500 (T6/S6).
#
# JSON requests (the fetch of the settings popover, V3/S3, and of the board
# view switcher, B7) answer instead with
# `head :no_content` on a valid update and `head :unprocessable_content`
# on an invalid one — the popover applies the choice live on the client
# and only needs the status.
class PreferencesController < ApplicationController
  def update
    saved = current_user.update(preference_params)

    return head(saved ? :no_content : :unprocessable_content) if request.format.json?

    redirect_back_or_to root_path
  end

  private

  def preference_params
    params.expect(preference: %i[skip_note_delete_confirmation notes_sort
                                 note_font note_text_size note_line_height note_width board_view])
  end
end
