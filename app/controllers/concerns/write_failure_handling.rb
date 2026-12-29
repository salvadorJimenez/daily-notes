# frozen_string_literal: true

# Shared error handling for FoldersController/NotesController/TasksController's
# `create!`/`update!`/`destroy!` write actions (WU5 notes-crud, WU3
# task-detail). Most Folder/Note/Board/Column write actions
# render *multiple* turbo_stream targets spread across the sidebar and main
# panel, so there is no single "form" to re-render on failure — a flash +
# redirect (same pattern as
# Users::RegistrationsController#ensure_registration_open!) is the simplest
# response Turbo already knows how to follow safely for those actions.
#
# BUT a redirect is actively wrong for a write action whose form lives
# inside a `turbo_frame_tag` (Task Detail's `task-detail-dialog`, or any
# `delete_confirmations/_dialog`'s `delete-dialog`): `fetch()` follows a
# redirect transparently, so a frame-scoped submission only ever sees the
# FINAL response (a 200), which makes Turbo report
# `event.detail.success == true` — `dialog_controller.js#handleSubmitEnd`'s
# `showError()` never fires, and the frame just silently swaps to whatever
# empty matching frame the redirect target happens to render, discarding
# the user's edit/delete with no feedback at all. `turbo_frame_request?`
# (set by the `Turbo-Frame` header Turbo's frame JS adds automatically)
# tells us whether the current request is frame-scoped; frame-scoped
# failures must render the current frame back in place with a non-2xx
# status instead, so Turbo correctly reports failure and
# `dialog_controller.js` can show its already-built error banner. See
# `#render_write_failure_in_frame` for the per-controller overrides.
#
# `create!`/`update!` can't fail validation via the params this app itself
# sends (see Folder#default_name / Note#default_title / Task#default_name's
# before_validation callbacks), so `RecordInvalid` here is a defensive net,
# not a reachable path today. `RecordNotDestroyed` and `StatementInvalid`
# cover genuine DB-level failures (deadlocks, dropped connections, statement
# timeouts) a bang method does not rescue on its own.
module WriteFailureHandling
  extend ActiveSupport::Concern

  WRITE_FAILURE_ALERT = 'No se pudo completar la acción. Inténtalo de nuevo.'

  included do
    rescue_from ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed, ActiveRecord::StatementInvalid,
                with: :handle_write_failure
  end

  private

  def handle_write_failure(exception)
    Log.warn('write action failed', message: exception.message, path: request.path, method: request.method)

    return render_write_failure_in_frame if turbo_frame_request?
    # A rename form: a redirect would be followed with the same PATCH. A 422
    # keeps the typed name on screen (failed_responses.js).
    return head :unprocessable_content if request.patch? && request.format.turbo_stream?

    redirect_to write_failure_redirect_path, alert: WRITE_FAILURE_ALERT
  end

  # Board-agnostic default (Folder/Note/Board creation failures have no
  # single "current board" to bounce back to). Board-scoped controllers
  # (Column/Task) override this to redirect back to the board being edited
  # instead of losing the user's context on the notes index.
  def write_failure_redirect_path
    root_path
  end

  # Default only reached by an action that both (a) reuses this concern and
  # (b) is somehow frame-scoped without a known frame to re-render (no
  # current action fits that today) — falls back to the old redirect
  # behavior rather than raising, since a redirect-that-gets-silently-
  # swallowed is still strictly safer than a 500. Controllers with a
  # genuinely frame-wrapped write action (TasksController#update/#destroy,
  # FoldersController#destroy, NotesController#destroy) override this to
  # re-render their own frame in place with `status: :unprocessable_content`.
  def render_write_failure_in_frame
    redirect_to write_failure_redirect_path, alert: WRITE_FAILURE_ALERT
  end
end
