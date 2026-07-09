# frozen_string_literal: true

require 'rails_helper'

# WU4 block CRUD (spec: note-editor "Static render vs. click-to-edit form
# per block type", "Autosave on blur, no explicit save button", "Checklist
# item checkbox is toggleable ... without opening the full edit form").
# Real browser driver required: clicking a Turbo Frame link, blurring a
# field to trigger the debounced `autosave` Stimulus controller, and
# submitting a `button_to` form in place are all real DOM/JS interactions a
# `:rack_test` driver cannot exercise.
RSpec.describe 'Block Editor (click-to-edit + autosave)', type: :system do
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

    # Turbo Drive submits this form asynchronously (see config/importmap.rb)
    # — wait for a post-login marker so later steps don't race ahead of the
    # redirect.
    expect(page).to have_content('NOTAS')
  end

  def blur(field)
    field.send_keys(:tab)
  end

  it 'edits a paragraph block via click-to-edit, autosaving on blur' do
    create(:block, :paragraph, note: note, content: { 'text' => 'Texto original' })
    visit note_path(note)

    find('.block--paragraph').click
    field = find('.block-form__textarea')
    field.set('Texto actualizado')
    blur(field)

    expect(page).to have_selector('.block--paragraph', text: 'Texto actualizado')
    expect(page).to have_no_selector('.block-form__textarea')
  end

  it 'edits a heading block via click-to-edit, autosaving on blur' do
    create(:block, :heading, note: note, content: { 'text' => 'Título original' })
    visit note_path(note)

    find('.block--heading').click
    field = find('.block-form--heading .block-form__text-input')
    field.set('Título actualizado')
    blur(field)

    expect(page).to have_selector('.block--heading', text: 'Título actualizado')
  end

  it 'edits a bulleted_list item via click-to-edit, autosaving on blur' do
    create(:block, :bulleted_list, note: note, content: { 'items' => ['Item original'] })
    visit note_path(note)

    find('.block--bulleted-list').click
    field = find('.block-form--bulleted-list .block-form__text-input')
    field.set('Item actualizado')
    blur(field)

    expect(page).to have_selector('.block--bulleted-list', text: 'Item actualizado')
  end

  it 'edits a table cell via click-to-edit, autosaving on blur, preserving the grid shape' do
    create(:block, :table, note: note, content: { 'columns' => %w[A B], 'rows' => [%w[a1 b1]] })
    visit note_path(note)

    find('.block--table').click
    expect(page).to have_selector('.block-form--table th', count: 2)

    field = find('.block-form--table .block-form__text-input', match: :first)
    field.set('x1')
    blur(field)

    expect(page).to have_selector('.block--table', text: 'x1')
    expect(page).to have_selector('.block-table thead th', count: 2)
  end

  it 'edits a checklist item text via click-to-edit, autosaving on blur' do
    create(:block, :checklist, note: note, content: { 'items' => [{ 'text' => 'Item original', 'checked' => false }] })
    visit note_path(note)

    find('.checklist-item__text', text: 'Item original').click
    field = find('.block-form--checklist .block-form__text-input')
    field.set('Item actualizado')
    blur(field)

    expect(page).to have_selector('.checklist-item__text', text: 'Item actualizado')
  end

  it 'toggles a checklist item checkbox without opening the full edit form' do
    create(:block, :checklist, note: note, content: { 'items' => [{ 'text' => 'Tarea', 'checked' => false }] })
    visit note_path(note)

    expect(page).to have_no_selector('.checklist-item--checked')

    find('.checklist-item__checkbox-btn').click

    expect(page).to have_selector('.checklist-item--checked', text: 'Tarea')
    expect(page).to have_no_selector('.block-form--checklist')
  end

  it 'toggling one checklist item does not clobber a concurrently-persisted edit to a sibling item' do
    block = create(:block, :checklist, note: note, content: {
                     'items' => [
                       { 'text' => 'Item A', 'checked' => false },
                       { 'text' => 'Item B', 'checked' => false },
                       { 'text' => 'Item C', 'checked' => false }
                     ]
                   })
    visit note_path(note)

    # Simulates a concurrent edit to Item A's text (e.g. from another tab)
    # that persists after this page's checklist last rendered, but before
    # Item B's checkbox below is toggled — the toggle's own submission must
    # not reintroduce the stale pre-edit "Item A" text.
    block.update!(content: {
                    'items' => [
                      { 'text' => 'Item A edited', 'checked' => false },
                      { 'text' => 'Item B', 'checked' => false },
                      { 'text' => 'Item C', 'checked' => false }
                    ]
                  })

    all('.checklist-item__checkbox-btn')[1].click

    expect(page).to have_selector('.checklist-item--checked', text: 'Item B')
    expect(page).to have_content('Item A edited')
    expect(block.reload.content['items']).to eq(
      [
        { 'text' => 'Item A edited', 'checked' => false },
        { 'text' => 'Item B', 'checked' => true },
        { 'text' => 'Item C', 'checked' => false }
      ]
    )
  end

  it 'does not submit or persist a change when the edit form is blurred unmodified' do
    block = create(:block, :paragraph, note: note, content: { 'text' => 'Texto sin cambios' })
    visit note_path(note)

    find('.block--paragraph').click
    field = find('.block-form__textarea')
    blur(field)

    # No edit was made before blur, so autosave must not submit at all: the
    # form stays open (no frame swap happened, since nothing was
    # submitted) and the stored content is untouched (spec: note-editor
    # "Unmodified blur does not create a spurious save conflict").
    expect(page).to have_selector('.block-form__textarea')
    expect(block.reload.content).to eq({ 'text' => 'Texto sin cambios' })
  end

  it 'does not submit or persist a change when the field is edited then cleared back to blank before blur' do
    block = create(:block, :paragraph, note: note, content: { 'text' => 'Texto original' })
    visit note_path(note)

    find('.block--paragraph').click
    field = find('.block-form__textarea')
    field.set('Texto temporal')
    field.set('')
    blur(field)

    # Give the 300ms debounce window a chance to fire before asserting
    # nothing happened — a bare `have_selector` check can otherwise
    # false-pass by observing the form before the timer runs.
    sleep 0.5

    # Blank content is skipped, same as an unmodified blur (design.md
    # decision #5: debounce + skip both no-op AND blank-content blur) — the
    # form stays open and the stored content is untouched.
    expect(page).to have_selector('.block-form__textarea')
    expect(block.reload.content).to eq({ 'text' => 'Texto original' })
  end

  it 'creates a new block via the "+ Agregar bloque" type picker, appended at the end' do
    create(:block, :paragraph, note: note, content: { 'text' => 'Primer bloque' })
    visit note_path(note)

    find('.add-block__trigger').click
    click_button 'Título'

    expect(page).to have_selector('.note-editor__blocks .block', count: 2)
    expect(note.blocks.order(:position).last.block_type).to eq('heading')
  end
end
