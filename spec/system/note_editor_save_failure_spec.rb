# frozen_string_literal: true

require 'rails_helper'

# visual-improvements V2 (follow-up from the native review advisories): how
# the editor reacts when the server refuses or fails a save (for example the
# 429 of the per-user throttle). Contract under test (editor_controller.js):
# a failed save shows the error status and keeps the document dirty; the next
# edit schedules a retry that sends the LATEST document; the browser `online`
# event retries right away; leaving the page flushes a dirty document.
# The refusal is injected in the browser (fetch answers 429 without reaching
# the server) so the stored note proves what really arrived.
FAILING_FETCH_JS = <<~JS
  window.__patch = { started: 0, refused: 0 }
  const realFetch = window.fetch.bind(window)
  window.__refuse = true
  window.fetch = async (url, options = {}) => {
    if ((options.method || 'GET') !== 'PATCH') return realFetch(url, options)
    window.__patch.started += 1
    if (window.__refuse) {
      window.__patch.refused += 1
      return new Response(null, { status: 429, headers: { 'Retry-After': '30' } })
    }
    return realFetch(url, options)
  }
JS

RSpec.describe 'Note editor when a save fails (429)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let(:editor) { find('.note-editor__document .ProseMirror') }
  let(:failed_text) { 'No se pudo guardar. Reintentando al seguir escribiendo.' }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
    visit note_path(note)
    editor.click
    page.execute_script(<<~JS)
      document.querySelector('[data-controller="editor"]')
        .setAttribute('data-editor-debounce-ms-value', '200')
    JS
    page.execute_script(FAILING_FETCH_JS)
  end

  def patch_count(key = 'started')
    page.evaluate_script("window.__patch.#{key}")
  end

  def wait_until(message, seconds: 10)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      raise "timed out waiting for: #{message}" if deadline_passed?(deadline)
      return if yield

      sleep 0.05
    end
  end

  def stored_text
    note.reload.body&.dig('content', 0, 'content', 0, 'text')
  end

  def accept_saves
    page.execute_script('window.__refuse = false')
  end

  it 'shows the error status and stores nothing while the save is refused' do
    editor.send_keys('hola')

    expect(page).to have_css('.note-editor__save-status--error', text: failed_text)
    expect(patch_count('refused')).to eq(1)
    expect(stored_text).to be_nil
  end

  it 'retries on the next edit and sends the latest document, then shows Guardado' do
    editor.send_keys('hola')
    expect(page).to have_css('.note-editor__save-status--error', text: failed_text)

    accept_saves
    editor.send_keys(' mundo')

    expect(page).to have_css('.note-editor__save-status', text: 'Guardado')
    expect(page).to have_no_css('.note-editor__save-status--error')
    wait_until('the retried document stored') { stored_text == 'hola mundo' }
  end

  it 'retries immediately when the browser comes back online, without a new edit' do
    editor.send_keys('hola')
    expect(page).to have_css('.note-editor__save-status--error', text: failed_text)

    accept_saves
    page.execute_script("window.dispatchEvent(new Event('online'))")

    wait_until('the retry on online') { stored_text == 'hola' }
    expect(page).to have_css('.note-editor__save-status', text: 'Guardado')
  end

  it 'flushes a document whose last save failed when the page is hidden' do
    editor.send_keys('hola')
    expect(page).to have_css('.note-editor__save-status--error', text: failed_text)

    accept_saves
    page.execute_script("window.dispatchEvent(new Event('pagehide'))")

    wait_until('the flush on pagehide') { stored_text == 'hola' }
  end
end
