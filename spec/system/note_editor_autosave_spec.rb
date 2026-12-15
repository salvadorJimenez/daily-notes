# frozen_string_literal: true

require 'rails_helper'

# visual-improvements V2 (S2): the autosave strategy of the continuous
# editor. One trailing debounce (default 1.5 s after the last edit), a max
# wait (default 10 s) so continuous typing still saves, and ONE save in
# flight at a time (an edit made while a save is pending queues exactly one
# follow-up that sends the latest document). The two timings are Stimulus
# values (data-editor-debounce-ms-value / data-editor-max-wait-ms-value) so
# the specs shorten them; the default-timing example uses the real defaults.
# Real browser (selenium_chrome_headless): timers and fetch are real; every
# wait is a deadline loop that RAISES (never Timeout.timeout).
# Counts PATCH starts and finishes; when HOLD_FIRST is true the FIRST PATCH
# is held until window.__releaseFirst() is called.
PATCH_COUNTER_JS = <<~JS
  window.__patch = { started: 0, finished: 0, bodies: [] }
  const realFetch = window.fetch.bind(window)
  let releaseFirst
  const firstGate = new Promise((resolve) => { releaseFirst = resolve })
  window.__releaseFirst = () => releaseFirst()
  window.fetch = async (url, options = {}) => {
    if ((options.method || 'GET') !== 'PATCH') return realFetch(url, options)
    window.__patch.started += 1
    window.__patch.bodies.push(options.body)
    const isFirst = window.__patch.started === 1
    if (HOLD_FIRST && isFirst) await firstGate
    try { return await realFetch(url, options) } finally { window.__patch.finished += 1 }
  }
JS

RSpec.describe 'Note editor autosave strategy (visual-improvements V2)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let(:editor) { find('.note-editor__document .ProseMirror') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  # Counts PATCH starts and finishes; with `hold_first` the FIRST PATCH
  # response is held until window.__releaseFirst() is called.
  def install_patch_counter(hold_first: false)
    page.execute_script(PATCH_COUNTER_JS.sub('HOLD_FIRST', hold_first.to_s))
  end

  def patch_count(key = 'started')
    page.evaluate_script("window.__patch.#{key}")
  end

  def set_timings(debounce_ms:, max_wait_ms:)
    page.execute_script(<<~JS)
      const group = document.querySelector('[data-controller="editor"]')
      group.setAttribute('data-editor-debounce-ms-value', '#{debounce_ms}')
      group.setAttribute('data-editor-max-wait-ms-value', '#{max_wait_ms}')
    JS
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

  it 'sends ONE save for typing with short pauses (default 1.5 s debounce), not one per pause' do
    visit note_path(note)
    editor.click
    install_patch_counter

    editor.send_keys('a')
    sleep 0.8
    editor.send_keys('b')
    sleep 0.8
    editor.send_keys('c')
    wait_until('the single trailing save') { patch_count('finished') >= 1 }
    sleep 2.0 # a second save, if the strategy were per-pause, would have started by now

    expect(patch_count).to eq(1)
    expect(stored_text).to eq('abc')
  end

  it 'still saves during continuous typing, at the max wait' do
    visit note_path(note)
    editor.click
    set_timings(debounce_ms: 700, max_wait_ms: 1600)
    install_patch_counter

    # An edit every 0.4 s never lets the 0.7 s debounce fire; only the max
    # wait can save while the user is still typing.
    6.times do |i|
      editor.send_keys(('a'.ord + i).chr)
      sleep 0.4
    end

    expect(patch_count).to be >= 1
    wait_until('the final save') { stored_text == 'abcdef' }
  end

  it 'keeps ONE save in flight: edits made meanwhile queue a single follow-up with the latest document' do
    visit note_path(note)
    editor.click
    set_timings(debounce_ms: 300, max_wait_ms: 5000)
    install_patch_counter(hold_first: true)

    editor.send_keys('a')
    wait_until('the first save to start') { patch_count == 1 }
    editor.send_keys('b')
    sleep 0.9 # well past the debounce while the first save is still held
    editor.send_keys('c')
    sleep 0.9

    expect(patch_count).to eq(1) # nothing overlapped the pending save

    page.execute_script('window.__releaseFirst()')
    wait_until('the queued follow-up to start and finish') { patch_count('finished') == 2 }

    expect(patch_count).to eq(2) # ONE follow-up, not one per edit
    wait_until('the latest document stored') { stored_text == 'abc' }
  end

  it 'still flushes immediately when the tab is hidden (nothing is lost on leaving)' do
    visit note_path(note)
    editor.click
    install_patch_counter

    editor.send_keys('adios')
    page.execute_script("window.dispatchEvent(new Event('pagehide'))")

    wait_until('the flush on pagehide') { stored_text == 'adios' }
    expect(patch_count).to eq(1)
  end
end
