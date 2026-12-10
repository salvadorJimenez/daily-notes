# frozen_string_literal: true

require 'rails_helper'

# notes-sidebar-improvements T5/S4: "Cuando elimino una nota esta bien que me
# pregunte, pero estaria cool que hubiera una opcion para que no me pregunte
# de nuevo." Per-user decision (L3/L10): notes only, database-backed,
# re-enableable. Real browser driver: ticking the dialog checkbox, the
# popover's button_to items, and the Turbo full-page refresh after
# PATCH /preferences are all real DOM/JS interactions.
RSpec.describe 'Note delete preference ("No volver a preguntar")', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note1) { create(:note, folder: folder, title: 'Nota uno') }
  let!(:note2) { create(:note, folder: folder, title: 'Nota dos') }
  let!(:note3) { create(:note, folder: folder, title: 'Nota tres') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def open_note_menu(row)
    row.hover
    row.find('.context-menu__trigger').click
  end

  def menu_option(row, label)
    row.find('.context-menu__option', text: label, match: :prefer_exact)
  end

  it 'asks again after the preference is re-enabled from the menu' do
    visit root_path
    find('.folder__header', text: 'Trabajo').click

    # 1. Delete with the checkbox ticked — the preference is stored.
    row = find('.note', text: 'Nota uno')
    open_note_menu(row)
    menu_option(row, 'Eliminar').click
    within('dialog.delete-dialog') { check 'No volver a preguntar' }
    within('dialog.delete-dialog') { click_button 'Eliminar' }

    expect(page).to have_no_selector('.note', text: 'Nota uno')
    expect(user.reload.skip_note_delete_confirmation).to be(true)

    # 2. The next note deletes immediately, no dialog.
    row = find('.note', text: 'Nota dos')
    open_note_menu(row)
    menu_option(row, 'Eliminar').click

    expect(page).to have_no_selector('dialog[open].delete-dialog')
    expect(page).to have_no_selector('.note', text: 'Nota dos')
    expect(Note.exists?(note2.id)).to be(false)

    # 3. Re-enable from the menu — the dialog asks again. The PATCH
    # redirects back and the sidebar re-renders server-side; the sidebar
    # remembers expanded folders (T9), so expand only if it is collapsed.
    row = find('.note', text: 'Nota tres')
    open_note_menu(row)
    menu_option(row, 'Pedir confirmación al eliminar').click
    # The PATCH redirects back and Turbo swaps in the re-rendered page: the
    # preference form disappears from the DOM exactly at the swap, so this
    # is a deterministic wait for the new server-rendered state (asserting
    # the flag before the swap races the in-flight PATCH).
    expect(page).to have_no_selector("form[action='#{preference_path}']")
    expect(user.reload.skip_note_delete_confirmation).to be(false)

    # Atomic expand-if-collapsed (a Turbo swap between find and an attribute
    # read would leave a stale element).
    page.execute_script(
      "const folder = [...document.querySelectorAll('.folder')].find((el) => el.textContent.includes('Trabajo'));" \
      "if (folder && folder.classList.contains('collapsed')) folder.querySelector('.folder__header').click()"
    )
    expect(page).to have_selector('.note', text: 'Nota tres')
    row = find('.note', text: 'Nota tres')
    open_note_menu(row)
    menu_option(row, 'Eliminar').click
    expect(page).to have_selector('dialog[open].delete-dialog',
                                  text: 'Esta acción no se puede deshacer.')
  end
end
