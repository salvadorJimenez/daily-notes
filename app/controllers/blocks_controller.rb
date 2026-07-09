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
    @block = @note.blocks.build(block_type: block_type, content: Blocks::Content.class_for(block_type).blank_content)

    # Defensive only: `blank_content` is always shape-valid, and
    # `block_type` only ever arrives from the trusted type-picker UI
    # (app/views/notes/_add_block.html.erb) — this branch has no known
    # trigger path.
    return head(:unprocessable_content) unless @block.save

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
    content_params = params.dig(:block, :content)&.to_unsafe_h || {}
    new_content = Blocks::Content.class_for(@block.block_type).from_params(content_params, @block.content)

    if @block.update(content: new_content)
      render partial: "blocks/#{@block.block_type}/show", locals: { block: @block }
    else
      Log.warn('block update failed', block_id: @block.id, errors: @block.errors.full_messages)
      render partial: "blocks/#{@block.block_type}/form", locals: { block: @block }, status: :unprocessable_content
    end
  end

  private

  def set_note
    @note = current_user.notes.find(params.expect(:note_id))
  end

  def set_block
    @block = current_user.blocks.find(params.expect(:id))
  end
end
