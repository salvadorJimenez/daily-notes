# frozen_string_literal: true

require 'rails_helper'

# WU2 block-reorder-ui (spec: block-reorder, reorder-persistence). Reorder
# LOGIC (renumbering, membership guard, cross-user rejection) is covered
# exhaustively at the request-spec level with synthetic `ids[]` params
# (spec/requests/blocks_spec.rb) — per design.md's testing strategy, these
# 2 system specs exist ONLY to prove the `sortable_controller.js`/SortableJS
# wiring itself: a real drag fires the PATCH and the new order survives a
# reload (success case), and a stubbed server-side failure reverts the drag
# and shows the error banner (failure case) — not re-testing the logic.
RSpec.describe 'Note Editor block reorder (drag-and-drop)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let!(:first_block) { create(:block, :paragraph, note: note, position: 0, content: { 'text' => 'First block' }) }
  let!(:second_block) { create(:block, :heading, note: note, position: 1, content: { 'text' => 'Second block' }) }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  it 'dragging a block via its handle fires the reorder PATCH and the new order persists on reload' do
    visit note_path(note)

    drag_block(second_block, before: first_block)

    expect(page.all('.block-row').map { |el| el['data-id'].to_i }).to eq([second_block.id, first_block.id])

    visit note_path(note)

    expect(page.all('.block-row').map { |el| el['data-id'].to_i }).to eq([second_block.id, first_block.id])
  end

  it 'reverts the dragged block to its pre-drag position and shows the error banner on a stubbed failure' do
    allow_any_instance_of(Block).to receive(:reposition_scope!)
      .and_raise(ActiveRecord::RecordNotFound, 'stub: reorder rejected')

    visit note_path(note)

    drag_block(second_block, before: first_block)

    expect(page).to have_selector('.sortable-error', text: 'No se pudo reordenar', visible: true)
    expect(page.all('.block-row').map { |el| el['data-id'].to_i }).to eq([first_block.id, second_block.id])
  end

  # Regression: `BlocksController#create`'s `turbo_stream.append` used to
  # render the raw per-type `_show` partial (a bare `turbo_frame_tag` with no
  # `.block-row`/`data-id`) straight into `#note-editor-blocks` — the SAME
  # element `sortable_controller.js` mounts as its `list` target. SortableJS
  # then treated that unwrapped append as a sortable item; `currentIds()`
  # read `undefined` off its missing `data-id`, and the server's
  # `reposition_scope!` membership guard rejected the WHOLE `ids[]` set (not
  # just the new block), breaking drag-reorder for every block in the note
  # until reload. This proves a block created via the picker is immediately
  # (same session, no reload) both draggable itself AND does not break
  # reordering of the pre-existing blocks around it.
  it 'a block created via the picker is immediately draggable and does not break reordering the rest of the note' do
    visit note_path(note)

    find('.add-block__trigger').click
    click_button 'Párrafo'

    expect(page).to have_selector('.block-row', count: 3)
    new_block = note.blocks.order(:position).last
    expect(page).to have_selector(".block-row[data-id='#{new_block.id}'] .block-row__handle")

    drag_block(second_block, before: first_block)

    expect(page.all('.block-row').map { |el| el['data-id'].to_i })
      .to eq([second_block.id, first_block.id, new_block.id])

    visit note_path(note)

    expect(page.all('.block-row').map { |el| el['data-id'].to_i })
      .to eq([second_block.id, first_block.id, new_block.id])
  end

  # Guards against the related race condition fixed alongside the bug above:
  # `sortable_controller.js` had no in-flight guard, so starting a second
  # drag before the first drag's PATCH resolved could apply a stale
  # `preDragOrder` snapshot on revert. The list must be non-draggable while a
  # reorder request is pending, and draggable again once it settles.
  it 'blocks starting a second drag while a reorder request is still in flight, and re-enables it once settled' do
    call_count = 0
    allow_any_instance_of(BlocksController).to receive(:reorder).and_wrap_original do |method|
      call_count += 1
      sleep 0.6
      method.call
    end

    visit note_path(note)

    drag_block(second_block, before: first_block)

    # The optimistic DOM move already happened; attempt a second drag while
    # the first request is still pending (server-side sleep above). If
    # dragging isn't disabled, this would move first_block again and fire a
    # second PATCH.
    drag_block(first_block, before: second_block)

    expect(page.all('.block-row').map { |el| el['data-id'].to_i }).to eq([second_block.id, first_block.id])

    sleep 1

    expect(call_count).to eq(1)
    expect(page.all('.block-row').map { |el| el['data-id'].to_i }).to eq([second_block.id, first_block.id])

    # Dragging works again now that the first request has settled.
    drag_block(first_block, before: second_block)

    expect(page.all('.block-row').map { |el| el['data-id'].to_i }).to eq([first_block.id, second_block.id])
  end

  # A plain `Capybara::Node::Element#drag_to` fires a single instantaneous
  # pointer jump from source to target (Capybara's Selenium base `drag_to`
  # does `click_and_hold` -> `move_to` -> `release` with no intermediate
  # movement), which is too abrupt for SortableJS's `forceFallback` mouse-
  # based drag detection to register — it needs a real intermediate
  # `mousemove` past a small threshold before it starts tracking the drag,
  # then a further move onto the target row before release. Driving
  # Selenium's `ActionBuilder` directly with an explicit small offset step
  # (+ pauses) in between reproduces that reliably in headless Chrome.
  def drag_block(block, before:)
    source = find(".block-row[data-id='#{block.id}'] .block-row__handle")
    target = find(".block-row[data-id='#{before.id}']")

    drag_action(source.native, target.native).perform
  end

  def drag_action(source, target)
    page.driver.browser.action
        .move_to(source)
        .pointer_down
        .pause(duration: 0.1)
        .move_by(0, -10, duration: 0.1)
        .pause(duration: 0.1)
        .move_to(target, duration: 0.3)
        .pause(duration: 0.2)
        .pointer_up
  end
end
