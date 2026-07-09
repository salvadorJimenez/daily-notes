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

  def login_as(user, password)
    visit new_user_session_path
    fill_in 'Email', with: user.email
    fill_in 'Contraseña', with: password
    click_button 'Iniciar sesión'

    # WU4 (block CRUD) activated client-side Turbo Drive for the first time
    # (config/importmap.rb/app/javascript/application.js) — the login form
    # now submits asynchronously, so a `visit`/`find` issued immediately
    # after `click_button` can race ahead of the redirect. Waiting for a
    # post-login marker makes every subsequent step deterministic.
    expect(page).to have_content('NOTAS')
  end

  it 'renders the title as large text at the top, above all 5 block types in position order' do
    create(:block, :paragraph, note: note, position: 0)
    create(:block, :heading, note: note, position: 1)
    create(:block, :checklist, note: note, position: 2)
    create(:block, :bulleted_list, note: note, position: 3)
    create(:block, :table, note: note, position: 4)

    visit note_path(note)

    expect(page).to have_selector('.note-editor > h1.note-editor__title:first-child', text: 'Plan de proyecto')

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
