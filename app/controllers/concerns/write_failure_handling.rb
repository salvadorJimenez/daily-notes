# frozen_string_literal: true

# Shared error handling for FoldersController/NotesController's `create!`/
# `update!`/`destroy!` write actions (WU5 notes-crud). Unlike
# BlocksController#save_block (which uses a non-bang `#update` + a 422
# re-render, because its Turbo Frame swap always has one obvious re-render
# target), Folder/Note write actions render *multiple* turbo_stream targets
# spread across the sidebar and main panel, so there is no single "form" to
# re-render on failure — a flash + redirect (same pattern as
# Users::RegistrationsController#ensure_registration_open!) is the simplest
# response Turbo already knows how to follow safely, regardless of which
# action failed.
#
# `create!`/`update!` can't fail validation via the params this app itself
# sends (see Folder#default_name / Note#default_title's before_validation
# callbacks), so `RecordInvalid` here is a defensive net, not a reachable
# path today. `RecordNotDestroyed` and `StatementInvalid` cover genuine
# DB-level failures (deadlocks, dropped connections, statement timeouts) a
# bang method does not rescue on its own.
module WriteFailureHandling
  extend ActiveSupport::Concern

  WRITE_FAILURE_ALERT = 'No se pudo completar la acción. Inténtalo de nuevo.'

  included do
    rescue_from ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed, ActiveRecord::StatementInvalid,
                with: :handle_write_failure
  end

  private

  def handle_write_failure(exception)
    Log.warn('write action failed', message: exception.message, path: request.path)
    redirect_to write_failure_redirect_path, alert: WRITE_FAILURE_ALERT
  end

  # Board-agnostic default (Folder/Note/Board creation failures have no
  # single "current board" to bounce back to). Board-scoped controllers
  # (Column/Task) override this to redirect back to the board being edited
  # instead of losing the user's context on the notes index.
  def write_failure_redirect_path
    root_path
  end
end
