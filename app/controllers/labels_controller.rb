# frozen_string_literal: true

# A board's color labels (boards-redesign B5, S3, S15), managed from the task
# detail dialog. `create` and `update` are fetched by labels_controller.js, so
# the dialog's unsaved task edits stay as they are: they answer with turbo
# streams, or with a 422 whose plain text says what was wrong. Deleting goes
# through the shared confirmation dialog, like every other delete.
class LabelsController < ApplicationController
  include WriteFailureHandling

  SAVE_FAILED = 'No se pudo guardar la etiqueta.'

  before_action :set_board
  before_action :set_label, except: :create

  def create
    @label = @board.labels.build(label_params)

    save_label do
      [
        turbo_stream.append('task-label-options', partial: 'labels/option',
                                                  locals: { label: @label, checked: false }),
        turbo_stream.append('task-label-editor-list', partial: 'labels/editor_row', locals: { label: @label })
      ]
    end
  end

  # The editor row is morphed so the keyboard focus stays in it.
  def update
    @label.assign_attributes(label_params)

    save_label do
      [
        turbo_stream.replace("label-option-pill-#{@label.id}", partial: 'labels/option_pill',
                                                               locals: { label: @label }),
        turbo_stream.replace("label-editor-#{@label.id}", partial: 'labels/editor_row', method: :morph,
                                                          locals: { label: @label }),
        *card_streams(@label.task_ids)
      ]
    end
  end

  def confirm_delete
    render partial: 'delete_confirmations/dialog', locals: confirmation_locals
  end

  def destroy
    task_ids = @label.task_ids
    @label.destroy!

    render turbo_stream: [
      turbo_stream.remove("label-option-#{@label.id}"),
      turbo_stream.remove("label-editor-#{@label.id}"),
      *card_streams(task_ids),
      turbo_stream.update('delete-dialog', '')
    ]
  end

  private

  def set_board
    @board = current_user.boards.find(params.expect(:board_id))
  end

  def set_label
    @label = @board.labels.find(params.expect(:id))
  end

  def label_params
    params.expect(label: %i[name color])
  end

  def save_label
    return render(turbo_stream: yield) if @label.save

    render plain: @label.errors.first.message, status: :unprocessable_content
  rescue ActiveRecord::RecordNotUnique
    render plain: Label::DUPLICATE_NAME, status: :unprocessable_content
  end

  # The cards that show the label, rendered again.
  def card_streams(task_ids)
    cards = current_user.tasks.where(id: task_ids).includes(:column, :checklist_items, task_labels: :label)
    cards.map { |task| turbo_stream.replace(task, partial: 'tasks/task', locals: { task: task }) }
  end

  def confirmation_locals
    { name: @label.name, body_copy: delete_copy(@label.task_labels.count),
      destroy_url: board_label_path(@board, @label) }
  end

  def delete_copy(count)
    case count
    when 0 then 'No la usa ninguna tarjeta. No se puede deshacer.'
    when 1 then 'La usa 1 tarjeta. Se quitará de ella; la tarjeta no se elimina. No se puede deshacer.'
    else "La usan #{count} tarjetas. Se quitará de ellas; las tarjetas no se eliminan. No se puede deshacer."
    end
  end

  # `create` and `update` are plain fetches: a redirect would read as success.
  def handle_write_failure(exception)
    return super if action_name == 'destroy'

    Log.warn('write action failed', message: exception.message, path: request.path, method: request.method)
    render plain: SAVE_FAILED, status: :unprocessable_content
  end

  def write_failure_redirect_path
    board_path(@board)
  end

  def render_write_failure_in_frame
    render partial: 'delete_confirmations/dialog', locals: confirmation_locals.merge(write_failed: true),
           status: :unprocessable_content
  end
end
