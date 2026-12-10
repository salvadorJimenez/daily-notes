# frozen_string_literal: true

require 'rails_helper'

# WU3 note-editor read-only (spec: note-editor "Blocks render in position
# order", "Note title is directly editable inline" — only the static render
# is covered here; click-to-edit/autosave arrive in WU4).
RSpec.describe 'Note Editor (read-only)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  it 'renders the title as large text at the top, above all 5 block types in position order' do
    create(:block, :paragraph, note: note, position: 0)
    create(:block, :heading, note: note, position: 1)
    create(:block, :checklist, note: note, position: 2)
    create(:block, :bulleted_list, note: note, position: 3)
    create(:block, :table, note: note, position: 4)

    visit note_path(note)

    # WU5 (notes-crud, task 5.11) wraps the title in a
    # `.note-editor__title-wrap` div for inline-edit (`inline_edit`
    # controller) — updated from a direct-child selector to a plain
    # descendant one, still asserting the same real behavior (title text at
    # the top, above the blocks), just no longer coupled to the exact
    # wrapper depth.
    # S13 (notes-sidebar-improvements): the title is now preceded by the
    # folder breadcrumb, so it is the first thing after it instead of the first
    # child — still at the top, above the blocks.
    expect(page).to have_selector('.note-editor__breadcrumb + .note-editor__title-wrap h1.note-editor__title',
                                  text: 'Plan de proyecto')

    # WU4 (block CRUD) wraps every block in a Turbo Frame for click-to-edit
    # (design.md decision #5), so `.block` is now a descendant, not a
    # direct child, of `.note-editor__blocks` — updated from `>` to a plain
    # descendant selector; still asserts the same real behavior (block
    # order/type), just no longer coupled to the exact wrapper depth.
    rendered_block_types = page.all('.note-editor__blocks .block').pluck(:class)
    expect(rendered_block_types).to eq(
      [
        'block block--paragraph',
        'block block--heading',
        'block block--checklist',
        'block block--bulleted-list',
        'block block--table'
      ]
    )
  end

  it 'renders checklist items with the correct static checked/unchecked state (no toggle interaction yet)' do
    create(:block, :checklist, note: note, position: 0)

    visit note_path(note)

    expect(page).to have_selector('.checklist-item', text: 'First item')
    expect(page).to have_no_selector('.checklist-item--checked', text: 'First item')
    expect(page).to have_selector('.checklist-item--checked', text: 'Second item')
  end

  it 'renders the table block as a fixed grid matching its stored columns/rows' do
    create(:block, :table, note: note, position: 0)

    visit note_path(note)

    expect(page).to have_selector('.block-table thead th', count: 2)
    expect(page).to have_selector('.block-table tbody tr', count: 2)
  end
end
