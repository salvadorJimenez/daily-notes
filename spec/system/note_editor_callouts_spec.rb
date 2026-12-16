# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T6 (S4, S6): colored callouts (/info /exito /advertencia
# /error) and emojis (/emoji). Real browser driver (selenium_chrome_headless):
# slash commands, computed styles and the debounced autosave are real
# DOM/JS behaviour a :rack_test driver cannot exercise. Stored `Note#body`
# assertions await the debounced save with a deadline loop that RAISES
# (never a swallowed timeout, never Timeout.timeout) over the shared
# fetch-settle helpers; every command is followed by the NEXT keystroke to
# prove where the caret really is.
CALLOUT_DEFAULT_EMOJIS = {
  'info' => "\u2139\uFE0F", 'exito' => "\u2705", 'advertencia' => "\u26A0\uFE0F", 'error' => "\u274C"
}.freeze

CALLOUT_STYLES_JS = <<~JS
  Array.from(document.querySelectorAll('.ProseMirror div[data-callout]')).map((el) => {
    const style = getComputedStyle(el)
    const before = getComputedStyle(el, '::before')
    const rect = el.getBoundingClientRect()
    const paragraph = el.querySelector('p').getBoundingClientRect()
    return {
      emoji: before.content,
      emojiLeft: rect.left + parseFloat(before.left),
      emojiPointerSelect: before.userSelect,
      textLeft: paragraph.left,
      background: style.backgroundColor,
      color: style.color,
      borderLeftColor: style.borderLeftColor,
      borderLeftWidth: style.borderLeftWidth,
      paddingLeft: style.paddingLeft,
      width: rect.width,
      parentWidth: el.parentElement.getBoundingClientRect().width -
        parseFloat(getComputedStyle(el.parentElement).paddingLeft) -
        parseFloat(getComputedStyle(el.parentElement).paddingRight)
    }
  })
JS

RSpec.describe 'Note editor callouts and emojis (continuous-editor T6)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let(:editor) { find('.note-editor__document .ProseMirror') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  [
    ['/info', 'info'], ['/exito', 'exito'], ['/advertencia', 'advertencia'], ['/error', 'error']
  ].each do |query, variant|
    it "runs #{query}: stores a #{variant} callout with its default emoji and keeps typing inside it" do
      visit note_path(note)
      editor.click
      install_fetch_tracker

      run_via_enter(query)
      editor.send_keys('Dentro') # the NEXT keystroke lands inside the callout
      wait_for_stored_state { callout_text(0) == 'Dentro' }

      expect(node_at(0)['type']).to eq('callout')
      expect(node_at(0)['attrs']).to eq('variant' => variant, 'emoji' => CALLOUT_DEFAULT_EMOJIS.fetch(variant))
      expect(node_at(0)['content'].pluck('type')).to eq(['paragraph'])
      expect(callout_text(0)).to eq('Dentro')
      expect(doc_texts.none? { |text| text.include?('/') }).to be(true)
    end
  end

  it 'wraps a paragraph that already has text, keeping the text and the caret after it' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    editor.send_keys('Cuidado')
    run_command_here('/advertencia')
    editor.send_keys('ahora') # run_command_here left one space after the text
    wait_for_stored_state { callout_text(0) == 'Cuidado ahora' }

    expect(node_at(0)['type']).to eq('callout')
    expect(node_at(0).dig('attrs', 'variant')).to eq('advertencia')
    expect(callout_text(0)).to eq('Cuidado ahora')
  end

  it 'turns a heading into a callout paragraph keeping its text' do
    note.update!(body: { type: 'doc', content: [
                   { type: 'heading', attrs: { level: 2 }, content: [{ type: 'text', text: 'Aviso' }] }
                 ] })
    visit note_path(note)
    editor.click
    install_fetch_tracker

    editor.send_keys(%i[control end])
    editor.send_keys(:end)
    run_command_here('/error')
    wait_for_stored_state { node_at(0)['type'] == 'callout' }

    expect(node_at(0).dig('attrs', 'variant')).to eq('error')
    expect(node_at(0).dig('content', 0, 'type')).to eq('paragraph')
    expect(callout_text(0)).to eq('Aviso ')
  end

  it 're-colors a callout with another status command (set semantics, never nests)' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/info')
    editor.send_keys('Nota')
    run_command_here('/exito')
    editor.send_keys('ok')
    wait_for_stored_state { callout_text(0) == 'Nota ok' && node_at(0).dig('attrs', 'variant') == 'exito' }

    expect(body['content'].pluck('type')).to eq(['callout'])
    expect(node_at(0)['attrs']).to eq('variant' => 'exito', 'emoji' => CALLOUT_DEFAULT_EMOJIS.fetch('exito'))
    expect(node_at(0)['content'].size).to eq(1)
  end

  [
    ['/texto', 'paragraph', nil], ['/h1', 'heading', 1], ['/lista', 'bulletList', nil],
    ['/code', 'codeBlock', nil]
  ].each do |query, type, level|
    it "runs #{query} inside a callout: the block leaves the callout and keeps its text" do
      note.update!(body: { type: 'doc', content: [
                     { type: 'callout', attrs: { variant: 'info', emoji: CALLOUT_DEFAULT_EMOJIS['info'] },
                       content: [{ type: 'paragraph', content: [{ type: 'text', text: 'Hola' }] }] }
                   ] })
      visit note_path(note)
      editor.click
      install_fetch_tracker

      editor.send_keys(%i[control end])
      editor.send_keys(:end)
      run_command_here(query)
      wait_for_stored_state { node_at(0)['type'] == type }

      expect(body['content'].pluck('type')).not_to include('callout')
      expect(node_at(0)['type']).to eq(type)
      expect(node_at(0).dig('attrs', 'level')).to eq(level) if level
      expect(doc_texts.join).to eq('Hola ') # the space typed to trigger the menu stays
    end
  end

  it 'leaves the callout with Enter on its empty last paragraph (the next key lands outside)' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/info')
    editor.send_keys('Uno', :enter, :enter, 'Fuera')
    wait_for_stored_state { body['content']&.pluck('type') == %w[callout paragraph] }

    expect(callout_text(0)).to eq('Uno')
    expect(node_at(1).dig('content', 0, 'text')).to eq('Fuera')
  end

  describe '/emoji' do
    it 'offers no emoji in the bare menu and lists all of them for /emoji' do
      visit note_path(note)
      editor.click

      editor.send_keys('/')
      expect(page).to have_selector('[role="option"]', count: 13)
      editor.send_keys('emoji')
      expect(page).to have_selector('[role="option"]', count: 16)
      expect(all('[role="option"]').map(&:text)).to include("\u{1F525} Fuego", "\u{2764}\u{FE0F} Corazón")
    end

    it 'inserts the emoji as text at the caret and the next keystroke continues after it' do
      visit note_path(note)
      editor.click
      install_fetch_tracker

      editor.send_keys('Hoy')
      run_command_here('/fuego')
      editor.send_keys(' ya')
      wait_for_stored_state { node_at(0).dig('content', 0, 'text') == "Hoy \u{1F525} ya" }

      expect(node_at(0)['type']).to eq('paragraph')
      expect(node_at(0).dig('content', 0, 'text')).to eq("Hoy \u{1F525} ya")
      expect(body['content'].size).to eq(1)
    end

    it 'inserts an emoji inside a callout paragraph' do
      visit note_path(note)
      editor.click
      install_fetch_tracker

      run_via_enter('/info')
      run_via_enter('/cohete')
      editor.send_keys('Listo')
      wait_for_stored_state { callout_text(0) == "\u{1F680}Listo" }

      expect(node_at(0)['type']).to eq('callout')
      expect(callout_text(0)).to eq("\u{1F680}Listo")
    end
  end

  describe 'rendering' do
    let(:callout_body) do
      { type: 'doc', content: %w[info exito advertencia error].map do |variant|
        { type: 'callout', attrs: { variant: variant, emoji: CALLOUT_DEFAULT_EMOJIS.fetch(variant) },
          content: [{ type: 'paragraph', content: [{ type: 'text', text: "Nota #{variant}" }] }] }
      end + [{ type: 'paragraph' }] }
    end

    before { note.update!(body: callout_body) }

    it 'draws four distinct full-width panels with the emoji in the gutter (computed styles)' do
      visit note_path(note)
      expect(page).to have_selector('.ProseMirror div[data-callout]', count: 4)

      panels = callout_styles
      expected_emojis = CALLOUT_DEFAULT_EMOJIS.values_at('info', 'exito', 'advertencia', 'error')
      expect(panels.pluck('emoji')).to eq(expected_emojis.map { |emoji| %("#{emoji}") })
      expect(panels.pluck('borderLeftColor').uniq.size).to eq(4)
      expect(panels.pluck('background').uniq.size).to eq(4)
      expect(panels.pluck('borderLeftWidth').uniq).to eq(['4px'])
      panels.each do |panel|
        # Full width of the document column, text clear of the emoji gutter.
        expect(panel['width']).to be_within(1.0).of(panel['parentWidth'])
        expect(panel['paddingLeft']).to eq('44px')
        expect(panel['emojiLeft']).to be < panel['textLeft']
        expect(panel['emojiPointerSelect']).to eq('none')
      end
    end

    it 'follows both themes (the tint changes with the theme, the text stays readable)' do
      visit note_path(note)
      expect(page).to have_selector('.ProseMirror div[data-callout]', count: 4)

      page.execute_script("document.documentElement.setAttribute('data-theme', 'light')")
      light = callout_styles
      page.execute_script("document.documentElement.setAttribute('data-theme', 'dark')")
      dark = callout_styles

      light.zip(dark).each do |light_panel, dark_panel|
        expect(dark_panel['background']).not_to eq(light_panel['background'])
        expect(dark_panel['color']).not_to eq(light_panel['color'])
        expect(dark_panel['borderLeftColor']).not_to eq(light_panel['borderLeftColor'])
      end
    end

    it 'exposes each callout as a labelled note for assistive technology' do
      visit note_path(note)
      expect(page).to have_selector('.ProseMirror div[data-callout]', count: 4)

      labels = page.evaluate_script(
        "Array.from(document.querySelectorAll('.ProseMirror div[data-callout]'))" \
        '.map((el) => [el.getAttribute("role"), el.getAttribute("aria-label")])'
      )
      expect(labels).to eq([
                             ['note', 'Nota informativa'], ['note', 'Nota de éxito'],
                             ['note', 'Nota de advertencia'], ['note', 'Nota de error']
                           ])
    end

    it 'opens a note that ends in a callout without sending any save' do
      note.update!(body: { type: 'doc', content: [callout_body[:content].first] })
      visit note_path(note)
      expect(page).to have_selector('.ProseMirror div[data-callout]', count: 1)
      install_fetch_tracker

      editor.click
      expect(page.evaluate_script('window.__fetchTracker.started')).to eq(0)
      expect(note.reload.body['content'].pluck('type')).to eq(['callout'])
    end
  end

  it 'does not force a trailing paragraph after a callout (editing inside it keeps the stored shape)' do
    note.update!(body: { type: 'doc', content: [
                   { type: 'callout', attrs: { variant: 'info', emoji: CALLOUT_DEFAULT_EMOJIS['info'] },
                     content: [{ type: 'paragraph', content: [{ type: 'text', text: 'Uno' }] }] }
                 ] })
    visit note_path(note)
    editor.click
    install_fetch_tracker

    editor.send_keys(%i[control end])
    editor.send_keys(:end, '!')
    wait_for_stored_state { callout_text(0) == 'Uno!' }

    expect(body['content'].pluck('type')).to eq(['callout'])
  end

  it 'clamps pasted callout HTML to the shape the server accepts (unknown variant, long emoji)' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    page.execute_script(<<~JS)
      document.querySelector('.ProseMirror').editor.commands.insertContent(
        '<div data-callout data-variant="hax" data-emoji="abcdef"><p>pegado</p></div>'
      )
    JS
    wait_for_stored_state { body['content']&.any? { |node| node['type'] == 'callout' } }

    callout = body['content'].find { |node| node['type'] == 'callout' }
    expect(callout['attrs']).to eq('variant' => 'info', 'emoji' => nil)
    expect(callout.dig('content', 0, 'content', 0, 'text')).to eq('pegado')
  end

  private

  def run_via_enter(query)
    editor.send_keys(query)
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:enter)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
  end

  # A space + the query typed at the caret (the space satisfies the trigger
  # rule), then Enter.
  def run_command_here(query)
    editor.send_keys(" #{query}")
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:enter)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
  end

  # Several updates can queue SEPARATE saves: loop (on real fetches, no
  # fixed sleeps) until the STORED document satisfies the block. The
  # deadline is checked BETWEEN Selenium calls and a timeout RAISES.
  def wait_for_stored_state
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 8
    loop do
      raise 'timed out waiting for the stored document state' if deadline_passed?(deadline)

      install_fetch_tracker
      fetches_before = page.evaluate_script('window.__fetchTracker.started')
      wait_for_fetch_settle(fetches_before)
      return if yield
    end
  end

  def body
    note.reload.body
  end

  def node_at(index)
    body.dig('content', index) || {}
  end

  def doc_texts
    walk = lambda do |node, acc|
      acc << node['text'] if node['text']
      node['content']&.each { |child| walk.call(child, acc) }
      acc
    end
    walk.call(body, [])
  end

  # The text of every paragraph inside the top-level callout, joined.
  def callout_text(index)
    node = node_at(index)
    return nil unless node['type'] == 'callout'

    walk = lambda do |child|
      [child['text'], *Array(child['content']).flat_map { |inner| walk.call(inner) }].compact
    end
    walk.call(node).join
  end

  # Computed style + geometry of every callout panel (and its ::before).
  def callout_styles
    page.evaluate_script(CALLOUT_STYLES_JS)
  end
end
