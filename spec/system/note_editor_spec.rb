# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T7b (S5): the note page shows ONLY the continuous
# editor (title + document) — the old block list, its drag handles and the
# "+ Agregar bloque" affordance were removed (the blocks stay in the
# database until the discard step T7e/S8 runs, but they are no longer
# rendered). Real browser driver required: the Tiptap mount and the
# ProseMirror contenteditable only exist in a rendered page.
RSpec.describe 'Note Editor (continuous document only)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  it 'renders the title as large text at the top, above the continuous document' do
    visit note_path(note)

    # The title sits below the folder breadcrumb (S13) and the fixed
    # formatting toolbar (visual-improvements V5), in that order, and the
    # ProseMirror surface is the note's only content area.
    expect(page).to have_selector(
      '.note-editor__breadcrumb + .note-editor__toolbar + .note-editor__title-wrap h1.note-editor__title',
      text: 'Plan de proyecto'
    )
    expect(page).to have_selector('.note-editor__document .ProseMirror')
  end

  it 'shows no old block UI: no block rows, drag handles, block forms or add-block affordance' do
    # Blocks still exist in the database for this note (the discard step
    # T7e/S8 removes their content later), yet none of the old block UI is
    # rendered anymore.
    create(:block, :paragraph, note: note, position: 0)
    create(:block, :heading, note: note, position: 1)
    create(:block, :checklist, note: note, position: 2)
    create(:block, :bulleted_list, note: note, position: 3)
    create(:block, :table, note: note, position: 4)

    visit note_path(note)

    expect(page).to have_no_selector('.block-row')
    expect(page).to have_no_selector('.block-row__handle')
    expect(page).to have_no_selector('.block')
    expect(page).to have_no_selector('.block-form__textarea')
    expect(page).to have_no_selector('.add-block__trigger')
    expect(page).to have_no_selector('[data-controller="sortable"]')
    # The one contenteditable document is the whole note body.
    expect(page.all('.note-editor__document .ProseMirror').size).to eq(1)
  end
end
