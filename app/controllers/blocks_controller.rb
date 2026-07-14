# frozen_string_literal: true

# Block CRUD (notes-core WU4, spec: note-editor). `create` appends a new
# Block at the end of its Note; `edit`/`update` drive the click-to-edit +
# autosave-on-blur Turbo Frame flow (design.md decision #5). Every action
# renders a `blocks/{type}/{show,form}` partial, and both partials
# self-wrap in `turbo_frame_tag(block)` — so whichever one an action
# renders, Turbo swaps the correct frame without the controller needing to
# know about frames itself.
class BlocksController < ApplicationController
  include PositionRetryable

  before_action :set_note, only: %i[create reorder]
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

    # Renders the SAME `blocks/row` wrapper `notes/_editor.html.erb` uses for
    # every pre-existing block (`.block-row` + `data-id` + drag handle) —
    # NOT the raw per-type `_show` partial. `#note-editor-blocks` is
    # `sortable_controller.js`'s `list` target; an unwrapped append there is
    # an untagged sortable child whose missing `data-id` breaks
    # `currentIds()`/`reposition_scope!`'s membership guard for the WHOLE
    # note's reorder, not just the new block (spec: block-reorder,
    # reorder-persistence).
    render turbo_stream: turbo_stream.append(
      'note-editor-blocks', partial: 'blocks/row', locals: { block: @block }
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

  # spec: block-reorder "Reorder shifts sibling positions contiguously",
  # reorder-persistence "A drop persists via a server request"/"Reorder is
  # atomic across the affected sibling scope". `@note.blocks.first` is any
  # member of the scope `reposition_scope!` (Positionable) needs to resolve
  # `positionable_parent`/the sibling collection — it does not matter which
  # sibling the call is made on. A cross-note/foreign/partial `ids[]`
  # (crafted request) is rejected by `reposition_scope!`'s own membership
  # guard, which raises `ActiveRecord::RecordNotFound` — already handled as
  # a non-redirecting 404 by `ApplicationController#render_not_found`
  # (WriteFailureHandling-consistent: never a redirect that a `fetch()`
  # would silently follow and misreport as success).
  def reorder
    @note.blocks.first&.reposition_scope!(params[:ids])
    head :ok
  end

  private

  def build_block(block_type)
    @note.blocks.build(block_type: block_type, content: Blocks::Content.class_for(block_type).blank_content)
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
