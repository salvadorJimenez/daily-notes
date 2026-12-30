# frozen_string_literal: true

# Shared by the specs that pin "a late answer or an old draft never replaces what
# is being typed" (odd/tasks/data-loss-audit.md, E1-E5 and F1-F5). Included
# explicitly by those specs.
module HeldRequestHelpers
  # Wraps the page's fetch (Turbo uses it too): the matching requests wait for
  # `release_requests` before reaching the server.
  HOLD_JS = <<~JS
    const [pattern, reads] = arguments
    const real = window.fetch
    let open
    const gate = new Promise((resolve) => { open = resolve })
    window.__held = 0
    window.__release = () => open()
    window.fetch = async (input, options) => {
      const method = (options?.method || 'GET').toUpperCase()
      const path = new URL(input.url || input, location.href).pathname
      if (path.match(pattern) && (method === 'GET') === reads) {
        window.__held += 1
        await gate
      }
      return real(input, options)
    }
  JS

  # `reads` holds GETs, otherwise everything that writes.
  def hold_requests(path, reads: false)
    page.execute_script(HOLD_JS, path, reads)
  end

  def wait_for_held(count = 1)
    wait_until("#{count} held request(s)") { page.evaluate_script('window.__held') >= count }
  end

  def release_requests
    page.execute_script('window.__release()')
  end

  def dialog
    'dialog.task-detail-dialog[open]'
  end

  def open_task(name)
    find('.task-card__name', text: name).click
    expect(page).to have_selector(dialog)
  end

  def close_dialog
    find("#{dialog} button[aria-label='Cerrar']").click
    expect(page).to have_no_selector('dialog[open]')
  end

  # A click on the backdrop, which keeps the unsaved edits.
  def close_outside
    page.driver.browser.action.move_to_location(5, 5).click.perform
    expect(page).to have_no_selector('dialog[open]')
  end

  def open_rename(row)
    # A folder's or column's own row, not the ones of what it holds.
    menu_owner = row.start_with?('#folder_', '#column_') ? "#{row} > :first-child" : row
    find(menu_owner).hover
    find("#{menu_owner} .context-menu__trigger").click
    find("#{menu_owner} .context-menu__option", text: 'Renombrar').click
  end

  def open_card_composer(column)
    find("#add-task-#{column.id} .add-task__trigger").click
    find("#add-task-#{column.id} .composer__field")
  end

  def open_creation(column, name = '')
    open_card_composer(column).send_keys(name)
    within("#add-task-#{column.id}") { click_button 'Más opciones' }
    expect(page).to have_selector('#new_task_name:focus')
  end
end
