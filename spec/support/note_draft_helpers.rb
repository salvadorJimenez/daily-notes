# frozen_string_literal: true

# Helpers for the specs that pin "the note's text survives" (odd/tasks/
# data-loss-audit.md, A1-A3). Included explicitly by those specs.
module NoteDraftHelpers
  # Wraps the page's fetch (Turbo uses it too) so a spec can hold or fail the
  # note saves (body and title) and hold the answer of one page visit. Survives Turbo
  # navigations, not a full page load.
  NET_CONTROL_JS = <<~JS
    const realFetch = window.fetch.bind(window)
    const net = window.__net = { save: null, page: null, pagePath: null, failSaves: 0, offline: false, lose: false, saves: 0 }
    net.hold = (kind) => {
      let open
      const gate = new Promise((resolve) => { open = resolve })
      net[kind] = { gate, open }
    }
    net.release = (kind) => { net[kind].open(); net[kind] = null }
    window.fetch = async (input, options = {}) => {
      const method = (options.method || 'GET').toUpperCase()
      const path = new URL(input instanceof Request ? input.url : input, location.href).pathname
      // Body and title saves alike, however the method travels.
      if ((method === 'PATCH' || method === 'POST') && path.match('^/notes/[0-9]+$')) {
        net.saves += 1
        if (net.save) await net.save.gate
        if (net.offline) throw new TypeError('Failed to fetch')
        if (net.failSaves) return new Response(null, { status: net.failSaves })
      }
      const response = await realFetch(input, options)
      if (method === 'PATCH' && net.lose) { net.lose = false; throw new TypeError('Failed to fetch') }
      if (method === 'GET' && path === net.pagePath && net.page) await net.page.gate
      return response
    }
  JS

  def editor
    find('.note-editor__document .ProseMirror')
  end

  def wait_until(message, seconds: 10)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      raise "timed out waiting for: #{message}" if deadline_passed?(deadline)
      return if yield

      sleep 0.05
    end
  end

  def document_of(text)
    { 'type' => 'doc',
      'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => text }] }] }
  end

  def stored_text
    Array(note.reload.body&.dig('content')).flat_map { |node| Array(node['content']) }.pluck('text').join
  end

  def expect_editor_text(text)
    expect(page).to have_css('.note-editor__document .ProseMirror', count: 1, exact_text: text)
  end

  def expect_status(text)
    expect(page).to have_css('.note-editor__save-status', exact_text: text)
  end

  def open_note(target = note)
    visit note_path(target)
    editor.click
  end

  # With the timers this long, only the flush on leaving can save.
  def hold_debounce
    page.execute_script(<<~JS)
      const element = document.querySelector('[data-controller="editor"]')
      element.setAttribute('data-editor-debounce-ms-value', '60000')
      element.setAttribute('data-editor-max-wait-ms-value', '60000')
    JS
  end

  def type_at_end(text)
    find('.note-editor__document .ProseMirror p').click
    editor.send_keys(:end, text)
  end

  # Marks the editor on screen, so that `expect_new_editor` can tell the next
  # render of the same note from this one.
  def mark_editor
    page.execute_script("document.querySelector('[data-controller=\"editor\"]').dataset.seen = '1'")
  end

  def expect_new_editor
    expect(page).to have_css('.note-editor:not([data-seen]) .note-editor__document .ProseMirror')
    expect(page).to have_no_css('[data-seen]')
  end

  def follow_note_link(target)
    click_link target.title, id: "note-link-#{target.id}"
    expect(page).to have_css('h1.note-editor__title', text: target.title)
  end

  def control_network
    page.execute_script(NET_CONTROL_JS)
  end

  def net(script)
    page.execute_script("window.__net.#{script}")
  end

  # The server takes `seconds` to start on each note body save.
  def with_slow_body_saves(seconds, &)
    slow = lambda do |*, payload|
      sleep seconds if payload[:controller] == 'NotesController' && payload[:method] == 'PATCH'
    end
    ActiveSupport::Notifications.subscribed(slow, 'start_processing.action_controller', &)
  end

  def draft_keys
    page.evaluate_script("Object.keys(sessionStorage).filter((key) => key.startsWith('dtl.note-draft.'))")
  end
end
