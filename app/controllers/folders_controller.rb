# frozen_string_literal: true

# Folder CRUD (notes-core WU5, spec: notes-crud). `create`/`update` never
# actually fail validation in practice — `Folder#default_name` (before_
# validation) defaults a blank/missing name to "Sin título" before the
# presence check ever runs (spec: "Creating a folder with an empty name
# falls back") — so `create!`/`update!` are used directly, with no
# validation-error branch. DB-level write failures (dropped connection,
# deadlock, etc.) are still real and are handled by `WriteFailureHandling`
# (`rescue_from` + flash + redirect, see app/controllers/concerns).
# `confirm_delete` renders the contents-aware Delete Confirmation Dialog
# (spec: "Contents-aware delete confirmation copy"); the real `destroy`
# cascades to Notes/Blocks via `dependent: :destroy` (PR1).
class FoldersController < ApplicationController
  include WriteFailureHandling
  include DeleteConfirmable

  before_action :set_folder, only: %i[update confirm_delete]
  before_action :set_folder_with_children, only: [:destroy]

  def create
    @folder = current_user.folders.create!(folder_params)

    render turbo_stream: [
      turbo_stream.append('folder-list', partial: 'folders/folder', locals: { folder: @folder }),
      turbo_stream.replace('new-folder-form', partial: 'folders/new_form')
    ]
  end

  # Only the row is rendered again: the notes, what is half-typed in one of them
  # and whether the folder is open stay (odd/tasks/data-loss-audit.md E3). The
  # breadcrumb of an open note of the folder follows the name (H2).
  def update
    @folder.update!(folder_params)

    parts = %i[row rename].map do |part|
      turbo_stream.replace(helpers.dom_id(@folder, part), partial: "folders/#{part}", locals: { folder: @folder })
    end
    breadcrumb = ".note-editor__breadcrumb-name[data-folder-id='#{@folder.id}']"

    render turbo_stream: [*parts, turbo_stream.action_all(:update, breadcrumb, ERB::Util.html_escape(@folder.name))]
  end

  # spec: notes-crud "Contents-aware delete confirmation copy" — an empty
  # Folder (0 notes) gets the same plain leaf-item copy as a Note; a Folder
  # with N >= 1 notes gets the cascade copy naming the exact count. Copy is
  # computed here, once, not in the shared dialog partial.
  def confirm_delete
    body_copy = cascade_delete_copy(@folder.notes.count, 'notas')

    render partial: 'delete_confirmations/dialog',
           locals: { name: @folder.name, body_copy: body_copy, destroy_url: folder_path(@folder) }
  end

  # spec: notes-crud "Confirming folder deletion removes its notes and
  # blocks" — cascade itself is enforced at the model layer
  # (`Folder has_many :notes, dependent: :destroy`, `Note has_many :blocks,
  # dependent: :destroy`, PR1); this action removes the sidebar row and closes
  # the dialog frame. An open note of the folder gives way to the empty state,
  # as a deleted note does (odd/tasks/data-loss-audit.md G1).
  def destroy
    @folder.destroy!

    render turbo_stream: [
      turbo_stream.remove(@folder),
      turbo_stream.update('delete-dialog', ''),
      turbo_stream.replace_all(".note-editor[data-folder-id='#{@folder.id}']", partial: 'notes/empty_state')
    ]
  end

  private

  def set_folder
    @folder = current_user.folders.find(params.expect(:id))
  end

  # `dependent: :destroy` cascades Folder -> Notes -> Blocks (PR1). Without
  # eager loading, that cascade re-queries `notes` for the folder and then
  # `blocks` per note as ActiveRecord walks the association tree — Bullet
  # correctly flags this as an N+1 (`USE eager loading detected`). Preload
  # both levels up front so the cascade destroy walks in-memory data only.
  def set_folder_with_children
    @folder = current_user.folders.includes(notes: :blocks).find(params.expect(:id))
  end

  def folder_params
    params.expect(folder: [:name])
  end

  # `destroy` is the only frame-scoped write action here — its confirm
  # button lives inside `delete_confirmations/_dialog`'s `delete-dialog`
  # frame (loaded by `confirm_delete`); `create`/`update` are not
  # frame-wrapped, so they never reach this method (see
  # WriteFailureHandling#handle_write_failure's `turbo_frame_request?`
  # branch). Recomputes the same contents-aware copy `confirm_delete` used,
  # since a failed `destroy!` leaves the folder (and its notes) intact.
  def render_write_failure_in_frame
    return super unless action_name == 'destroy'

    body_copy = cascade_delete_copy(@folder.notes.count, 'notas')

    render partial: 'delete_confirmations/dialog',
           locals: { name: @folder.name, body_copy: body_copy, destroy_url: folder_path(@folder), write_failed: true },
           status: :unprocessable_content
  end
end
