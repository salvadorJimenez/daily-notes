# frozen_string_literal: true

# Block CRUD (notes-core WU4, spec: note-editor). `create` appends a new
# Block at the end of its Note; `edit`/`update` drive the click-to-edit +
# autosave-on-blur Turbo Frame flow (design.md decision #5). Every action
# renders a `blocks/{type}/{show,form}` partial, and both partials
# self-wrap in `turbo_frame_tag(block)` — so whichever one an action
# renders, Turbo swaps the correct frame without the controller needing to
# know about frames itself.
class BlocksController < ApplicationController
  before_action :set_note, only: [:create]
  before_action :set_block, only: %i[edit update]

  # spec: note-editor "Static render vs. click-to-edit form per block type"
  def edit
    render partial: "blocks/#{@block.block_type}/form", locals: { block: @block }
  end

  # spec: note-editor "New blocks append at the end" — content starts blank
  # per type (`Blocks::Content::*.blank_content`); `position` is assigned by
  # `Block#assign_next_position` (app/models/block.rb), not computed here.
  def create
    block_type = params.expect(:block_type)
    @block = build_block(block_type)

    # Defensive only: `blank_content` is always shape-valid, and
    # `block_type` only ever arrives from the trusted type-picker UI
    # (app/views/notes/_add_block.html.erb) — this branch has no known
    # trigger path.
    return head(:unprocessable_content) unless save_with_position_retry(@block)

    render turbo_stream: turbo_stream.append(
      'note-editor-blocks', partial: "blocks/#{@block.block_type}/show", locals: { block: @block }
    )
  rescue KeyError
    # A tampered/crafted request can send a `block_type` outside
    # `Blocks::Content::CLASS_NAMES` (the type-picker UI only ever offers
    # the 5 valid types) — reject gracefully instead of letting the
    # `KeyError` from `Blocks::Content.class_for` bubble into a 500.
    Log.warn('block create rejected: unknown block_type', block_type: block_type)
    head :unprocessable_content
  end

  # spec: note-editor "Autosave on blur, no explicit save button". Content
  # is parsed/coerced by the same `Blocks::Content::*` PORO that validates
  # it (design.md decisions #3/#6) — the controller never hand-shapes JSONB.
  def update
    return update_checklist_toggle if params[:block].key?(:toggle)

    content_params = params.dig(:block, :content)&.to_unsafe_h || {}
    new_content = Blocks::Content.class_for(@block.block_type).from_params(content_params, @block.content)

    save_block(new_content)
  end

  private

  def build_block(block_type)
    @note.blocks.build(block_type: block_type, content: Blocks::Content.class_for(block_type).blank_content)
  end

  # Two concurrent `POST /notes/:id/blocks` for the same note can both
  # compute the same next `position` (`Block#assign_next_position` reads
  # `note.blocks.maximum(:position)` without a lock) — the DB's unique
  # index on `(note_id, position)` correctly rejects the second insert
  # with `ActiveRecord::RecordNotUnique`, which `#save` does not rescue on
  # its own. Retry once with a freshly recomputed position instead of
  # letting it crash into a 500. A second collision within the same
  # retry is not retried further — vanishingly unlikely for two retries in
  # a row, and left as a documented gap rather than an unbounded retry
  # loop or a full optimistic-locking redesign (out of scope here).
  def save_with_position_retry(block, retried: false)
    block.save
  rescue ActiveRecord::RecordNotUnique
    raise if retried

    block.position = nil
    save_with_position_retry(block, retried: true)
  end

  # spec: note-editor "Checklist item checkbox is toggleable ... without
  # opening the full edit form" — the checkbox button only submits the
  # toggled index + its new `checked` value (`BlocksHelper#checklist_toggle_params`),
  # not the full items array. `#reload` re-reads the block's CURRENTLY
  # persisted content from the DB right before mutating, so only the
  # targeted item's `checked` flag changes — any sibling item edited since
  # this page last rendered is left exactly as currently persisted, not
  # overwritten by stale render-time data.
  def update_checklist_toggle
    @block.reload

    toggle = params.dig(:block, :toggle)
    index = toggle[:index].to_i
    checked = ActiveModel::Type::Boolean.new.cast(toggle[:checked])

    items = @block.content['items']
    items[index] = items[index].merge('checked' => checked)

    save_block({ 'items' => items })
  end

  def save_block(new_content)
    if @block.update(content: new_content)
      render partial: "blocks/#{@block.block_type}/show", locals: { block: @block }
    else
      Log.warn('block update failed', block_id: @block.id, errors: @block.errors.full_messages)
      render partial: "blocks/#{@block.block_type}/form", locals: { block: @block }, status: :unprocessable_content
    end
  end

  def set_note
    @note = current_user.notes.find(params.expect(:note_id))
  end

  def set_block
    @block = current_user.blocks.find(params.expect(:id))
  end
end
