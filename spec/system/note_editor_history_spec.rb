# frozen_string_literal: true

require 'rails_helper'

# The note editor across the browser's history. Turbo restores Back/Forward
# from its snapshot cache, so the restored page must show what was last typed,
# not the document the server first rendered: otherwise the next autosave
# overwrites the newer saved text. Real browser: the history, the snapshot
# cache and the Tiptap mount only exist in a rendered page.
RSpec.describe 'Note editor after browser Back and Forward', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let!(:other_note) { create(:note, folder: folder, title: 'Otra nota') }
  let!(:board) { create(:board, user: user, name: 'Tablero uno') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  def editor
    find('.note-editor__document .ProseMirror')
  end

  def wait_until(message, seconds: 10)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      # deadline_passed? comes from spec/support/system_helpers.rb.
      raise "timed out waiting for: #{message}" if deadline_passed?(deadline)
      return if yield

      sleep 0.05
    end
  end

  def stored_text
    Array(note.reload.body&.dig('content')).flat_map { |node| Array(node['content']) }.pluck('text').join
  end

  # Opens the note's page and clicks into its empty document.
  def open_note
    visit note_path(note)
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

  # The restored snapshot keeps the attributes set by `hold_debounce`.
  def release_debounce
    page.execute_script(<<~JS)
      const element = document.querySelector('[data-controller="editor"]')
      element.removeAttribute('data-editor-debounce-ms-value')
      element.removeAttribute('data-editor-max-wait-ms-value')
    JS
  end

  def type_and_wait_for_save(text)
    editor.send_keys(text)
    expect(page).to have_css('.note-editor__save-status', text: 'Guardado')
    wait_until('the text stored') { stored_text.end_with?(text) }
  end

  def type_without_saving(text)
    hold_debounce
    editor.send_keys(text)
    expect(stored_text).not_to include(text)
  end

  def follow_note_link(target)
    click_link target.title, id: "note-link-#{target.id}"
    expect(page).to have_css('h1.note-editor__title', text: target.title)
  end

  def follow_board_link
    click_link board.name
    expect(page).to have_current_path(board_path(board))
    expect(page).to have_no_css('.note-editor')
  end

  def expect_note_page(target = note)
    expect(page).to have_current_path(note_path(target))
    expect(page).to have_css("#editor_note_#{target.id}")
  end

  # The restored editor shows `text`, and typing more keeps it in the store.
  def expect_text_kept(text)
    expect(page).to have_css('.note-editor__document .ProseMirror', count: 1, exact_text: text)
    release_debounce
    find('.note-editor__document .ProseMirror p').click
    editor.send_keys(' mundo')
    wait_until("'#{text} mundo' stored") { stored_text == "#{text} mundo" }
  end

  describe 'the document' do
    it 'keeps a saved edit after going to another note and pressing Back' do
      open_note
      type_and_wait_for_save('hola')
      follow_note_link(other_note)

      page.go_back

      expect_note_page
      expect_text_kept('hola')
    end

    it 'keeps an edit flushed on leave after going to another note and pressing Back' do
      open_note
      type_without_saving('hola')
      follow_note_link(other_note)
      wait_until('the flush on leave') { stored_text == 'hola' }

      page.go_back

      expect_note_page
      expect_text_kept('hola')
    end

    it 'keeps a saved edit after going to a board and pressing Back' do
      open_note
      type_and_wait_for_save('hola')
      follow_board_link

      page.go_back

      expect_note_page
      expect_text_kept('hola')
    end

    it 'keeps an edit flushed on leave after going to a board and pressing Back' do
      open_note
      type_without_saving('hola')
      follow_board_link
      wait_until('the flush on leave') { stored_text == 'hola' }

      page.go_back

      expect_note_page
      expect_text_kept('hola')
    end

    it 'keeps a saved edit after pressing Back and then Forward' do
      visit note_path(other_note)
      follow_note_link(note)
      editor.click
      type_and_wait_for_save('hola')

      page.go_back
      expect_note_page(other_note)
      page.go_forward

      expect_note_page
      expect_text_kept('hola')
    end

    it 'keeps an edit flushed by Back after pressing Forward' do
      visit note_path(other_note)
      follow_note_link(note)
      editor.click
      type_without_saving('hola')

      page.go_back
      expect_note_page(other_note)
      wait_until('the flush on leave') { stored_text == 'hola' }
      page.go_forward

      expect_note_page
      expect_text_kept('hola')
    end
  end

  describe 'the title' do
    it 'retries on blur a title whose Enter submit failed' do
      visit note_path(note)
      page.driver.browser.network_conditions = { offline: true, latency: 0, throughput: 0 }
      rename('Plan nuevo')
      find('.note-editor__title-input').send_keys(:enter)
      sleep 1 # the failed submit has no visible result to wait for
      page.driver.browser.delete_network_conditions

      find('.note-editor__breadcrumb', match: :first).click

      wait_until('the retried title') { note.reload.title == 'Plan nuevo' }
    end

    def rename(title)
      find('h1.note-editor__title').click
      find('.note-editor__title-input').send_keys(title)
    end

    def save_title_by_leaving_the_field(title)
      find('.note-editor__title-input').send_keys(:tab)
      expect(page).to have_css('h1.note-editor__title', text: title)
      expect(note.reload.title).to eq(title)
    end

    def expect_title_kept(title)
      expect(page).to have_css('h1.note-editor__title', exact_text: title)
      rename([:arrow_right, ' final'])
      find('.note-editor__title-input').send_keys(:tab)
      wait_until("'#{title} final' stored") { note.reload.title == "#{title} final" }
    end

    # The titles the server received by PATCH while the block ran.
    def title_saves
      titles = []
      record = ->(event) { titles << event.payload[:params].dig('note', 'title') }
      ActiveSupport::Notifications.subscribed(record, 'process_action.action_controller') do
        yield
        sleep 1 # a second request, if any, would have arrived by now
      end
      titles.compact
    end

    it 'sends a title left before its debounce once and updates the sidebar of the next page' do
      visit note_path(note)

      saves = title_saves do
        rename('Plan nuevo')
        follow_note_link(other_note)
        expect(page).to have_css("#note-link-#{note.id}", text: 'Plan nuevo')
      end

      expect(saves).to eq(['Plan nuevo'])
    end

    it 'sends a title submitted with Enter once' do
      visit note_path(note)

      saves = title_saves do
        rename(['Plan nuevo', :enter])
        expect(page).to have_css('h1.note-editor__title', text: 'Plan nuevo')
      end

      expect(saves).to eq(['Plan nuevo'])
    end

    it 'sends nothing when leaving with an unchanged or a blank title' do
      visit note_path(note)

      saves = title_saves do
        find('h1.note-editor__title').click
        follow_note_link(other_note)
        page.go_back
        expect_note_page
        rename(:backspace)
        follow_note_link(other_note)
        page.go_back
        expect_note_page
        expect(page).to have_css('h1.note-editor__title', exact_text: 'Plan de proyecto')
      end

      expect(saves).to be_empty
      expect(note.reload.title).to eq('Plan de proyecto')
    end

    it 'keeps a saved title after going to another note and pressing Back' do
      visit note_path(note)
      rename('Plan nuevo')
      save_title_by_leaving_the_field('Plan nuevo')
      follow_note_link(other_note)

      page.go_back

      expect_note_page
      expect_title_kept('Plan nuevo')
    end

    it 'keeps a title left before its debounce fired, after pressing Back' do
      visit note_path(note)
      rename('Plan nuevo')
      follow_note_link(other_note)
      wait_until('the title saved on leave') { note.reload.title == 'Plan nuevo' }

      page.go_back

      expect_note_page
      expect_title_kept('Plan nuevo')
    end

    it 'keeps a title left with the Back button while still in the field' do
      visit note_path(other_note)
      follow_note_link(note)
      rename('Plan nuevo')

      page.go_back
      expect_note_page(other_note)
      wait_until('the title saved on leave') { note.reload.title == 'Plan nuevo' }
      page.go_forward

      expect_note_page
      expect_title_kept('Plan nuevo')
    end

    it 'keeps a saved title after pressing Back and then Forward' do
      visit note_path(other_note)
      follow_note_link(note)
      rename('Plan nuevo')
      save_title_by_leaving_the_field('Plan nuevo')

      page.go_back
      expect_note_page(other_note)
      page.go_forward

      expect_note_page
      expect_title_kept('Plan nuevo')
    end
  end
end
