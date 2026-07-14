# frozen_string_literal: true

require 'rails_helper'

# WU3 column-reorder-ui (spec: column-reorder, reorder-persistence). Reorder
# LOGIC (renumbering, membership guard, cross-user rejection) is covered
# exhaustively at the request-spec level with synthetic `ids[]` params
# (spec/requests/columns_spec.rb) — per design.md's testing strategy, these
# system specs exist ONLY to prove `sortable_controller.js` (built WU2,
# reused here UNMODIFIED)/SortableJS wiring itself: a real drag fires the
# PATCH and the new order survives a reload (success case), and a stubbed
# server-side failure reverts the drag and shows the error banner (failure
# case) — not re-testing the logic. Drag helpers mirror
# `spec/system/note_editor_reorder_spec.rb` exactly (same `forceFallback`
# SortableJS config, same reason a plain `Capybara#drag_to` isn't reliable).
RSpec.describe 'Board View column reorder (drag-and-drop)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done at 0/1/2
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
  let!(:done) { board.columns.find_by(name: 'Done') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  it 'dragging a column via its handle fires the reorder PATCH and the new order persists on reload' do
    visit board_path(board)

    drag_column(done, before: todo)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i }).to eq([done.id, todo.id, in_progress.id])

    visit board_path(board)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i }).to eq([done.id, todo.id, in_progress.id])
  end

  it 'reverts the dragged column to its pre-drag position and shows the error banner on a stubbed failure' do
    allow_any_instance_of(Column).to receive(:reposition_scope!)
      .and_raise(ActiveRecord::RecordNotFound, 'stub: reorder rejected')

    visit board_path(board)

    drag_column(done, before: todo)

    expect(page).to have_selector('.sortable-error', text: 'No se pudo reordenar', visible: true)
    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i }).to eq([todo.id, in_progress.id, done.id])
  end

  # Regression, mirrors the block-create fix `note_editor_reorder_spec.rb`
  # proves: `ColumnsController#create` already rendered the SAME wrapped
  # `columns/column` partial the initial board render uses (unlike
  # `BlocksController#create`'s original bug), so this proves a column
  # created via the inline affordance is immediately (same session, no
  # reload) both draggable itself AND does not break reordering the columns
  # around it.
  it 'a column created via the affordance is immediately draggable and does not break reordering the rest' do
    visit board_path(board)

    find('.column__add-trigger').click
    field = find('.column__add-form .inline-form__input')
    field.set('Review')
    field.send_keys(:enter)

    expect(page).to have_selector('.column__name', text: 'Review')
    new_column = board.columns.order(:position).last
    expect(page).to have_selector(".column[data-id='#{new_column.id}'] .block-row__handle")

    drag_column(done, before: todo)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([done.id, todo.id, in_progress.id, new_column.id])

    visit board_path(board)

    expect(page.all('.column[data-id]').map { |el| el['data-id'].to_i })
      .to eq([done.id, todo.id, in_progress.id, new_column.id])
  end

  def drag_column(column, before:)
    source = find(".column[data-id='#{column.id}'] .block-row__handle")
    target = find(".column[data-id='#{before.id}']")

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
