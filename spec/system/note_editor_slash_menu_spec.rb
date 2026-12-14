# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T4 (S6): the `/` slash menu (Confluence-like, keyboard
# driven). Real browser driver (selenium_chrome_headless): typing `/`,
# filtering, arrow navigation and the debounced autosave are real
# DOM/JS interactions a :rack_test driver cannot exercise. Stored `Note#body`
# assertions await the debounced save with the shared fetch-settle helpers
# (no fixed sleeps), same pattern as note_editor_lists_spec.rb.
RSpec.describe 'Note editor slash menu (continuous-editor T4)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
  let(:editor) { find('.note-editor__document .ProseMirror') }
  let(:menu) { find('.note-editor__slash-menu[role="listbox"]') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  # The short-viewport example resizes the shared browser; restore it even
  # when the example fails, or every later example runs in the tiny window.
  after do
    page.driver.browser.manage.window.resize_to(1280, 800)
  rescue Capybara::NotSupportedByDriverError
    nil
  end

  it 'opens on / in an empty paragraph, lists the seven commands and wires the ARIA contract' do
    visit note_path(note)
    editor.click

    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu[role="listbox"]')
    options = all('[role="option"]')
    expect(options.map(&:text)).to eq(
      ['Título 1', 'Título 2', 'Título 3', 'Lista con viñetas', 'Lista de tareas', 'Bloque de código', 'Texto normal']
    )
    expect(options.first['aria-selected']).to eq('true')
    expect(options.last['aria-selected']).to eq('false')

    expect(editor['aria-expanded']).to eq('true')
    expect(editor['aria-controls']).to eq(menu['id'])
    expect(editor['aria-activedescendant']).to eq(options.first['id'])
  end

  it 'filters by label or keywords, ignoring case and accents' do
    visit note_path(note)
    editor.click

    editor.send_keys('/cod')
    expect(page).to have_selector('[role="option"]', text: 'Bloque de código')
    expect(page).to have_selector('[role="option"]', count: 1)

    3.times { editor.send_keys(:backspace) }
    expect(page).to have_selector('[role="option"]', count: 7)

    editor.send_keys('h2')
    expect(page).to have_selector('[role="option"]', text: 'Título 2')
    expect(page).to have_selector('[role="option"]', count: 1)

    2.times { editor.send_keys(:backspace) }
    editor.send_keys('vinetas')
    expect(page).to have_selector('[role="option"]', text: 'Lista con viñetas')
    expect(page).to have_selector('[role="option"]', count: 1)
  end

  it 'moves the active item with ArrowDown/ArrowUp, wrapping around, with aria following' do
    visit note_path(note)
    editor.click

    editor.send_keys('/')
    expect(page).to have_selector('[role="option"]', count: 7)

    editor.send_keys(:arrow_down)
    expect(editor['aria-activedescendant']).to eq(option_at(1)['id'])
    expect(option_at(1)['aria-selected']).to eq('true')

    2.times { editor.send_keys(:arrow_up) } # wraps to the last item
    expect(editor['aria-activedescendant']).to eq(option_at(6)['id'])
    expect(option_at(6)['aria-selected']).to eq('true')
    expect(option_at(0)['aria-selected']).to eq('false')

    editor.send_keys(:arrow_down) # wraps back to the first item
    expect(editor['aria-activedescendant']).to eq(option_at(0)['id'])
    expect(option_at(0)['aria-selected']).to eq('true')
  end

  # One example per command: each rule gets its own short browser session (a
  # single long session that ran all seven in a row made chromedriver crash
  # on teardown on some machines, which is a driver problem, not an app one).
  [
    ['/h1', 'heading', 1],
    ['/h2', 'heading', 2],
    ['/h3', 'heading', 3],
    ['/lista', 'bulletList', nil],
    ['/tareas', 'taskList', nil],
    ['/texto', 'paragraph', nil],
    ['/code', 'codeBlock', nil]
  ].each do |query, node_type, level|
    it "runs #{query} with Enter, stores #{[node_type, level].compact.join(' ')} and leaves no /query text" do
      visit note_path(note)
      editor.click
      install_fetch_tracker

      run_via_enter(query)
      wait_for_stored_state { stored_type_at(0) == node_type && (level.nil? || level_at(0) == level) }
      # The wait alone must never carry the assertion (a swallowed timeout
      # used to make it pass vacuously): the stored node is asserted
      # directly.
      expect(stored_type_at(0)).to eq(node_type)
      expect(level_at(0)).to eq(level) if level

      expect(doc_texts.none? { |text| text.include?('/') }).to be(true)
    end
  end

  it 'Escape closes the menu and keeps the typed text as normal text' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    editor.send_keys('/h1')
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:escape)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
    expect(editor['aria-expanded']).to be_nil

    wait_for_stored_state { stored_type_at(0) == 'paragraph' && text_at(0) == '/h1' }
    expect(stored_type_at(0)).to eq('paragraph')
    expect(text_at(0)).to eq('/h1')
  end

  # BLOCKER 2 regression: after Escape the menu must stay closed while the
  # caret stays inside the SAME query (the query may keep growing or
  # shrinking); it must not silently re-arm on the next keystroke — that
  # made Enter run a command and DELETE text the user had kept.
  it 'Escape keeps the menu closed while the caret stays inside the same query' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    editor.send_keys('/cod')
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:escape)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)

    editor.send_keys('e')
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)

    editor.send_keys(:enter)
    wait_for_stored_state { stored_type_at(0) == 'paragraph' && text_at(0) == '/code' }
    expect(stored_type_at(0)).to eq('paragraph')
    expect(text_at(0)).to eq('/code')
  end

  # ADVISORY: a click outside the editor is not a command — the menu must
  # close and the typed /query text must stay as normal text.
  it 'closes when clicking outside the editor, leaving the typed text in place' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    editor.send_keys('/h1')
    expect(page).to have_selector('.note-editor__slash-menu')

    find('.note-editor__breadcrumb').click
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)

    wait_for_stored_state { stored_type_at(0) == 'paragraph' && text_at(0) == '/h1' }
    expect(stored_type_at(0)).to eq('paragraph')
    expect(text_at(0)).to eq('/h1')
  end

  # BLOCKER 1 regression: the slash-menu CSS rule must actually be applied
  # (a `//` comment line in the stylesheet made the browser drop the whole
  # rule: the menu rendered position:static and transparent at the window
  # corner instead of fixed at the caret) and the popup must sit AT the
  # caret — anchored over the suggestion's query decoration.
  it 'applies the menu styles and anchors the popup at the query' do
    visit note_path(note)
    editor.click

    # After a space (not only in an empty document) the menu opens too.
    editor.send_keys('Hola /')
    expect(page).to have_selector('.note-editor__slash-menu')

    computed = page.evaluate_script(<<~JS)
      (() => {
        const menu = document.querySelector('.note-editor__slash-menu');
        const deco = document.querySelector('.ProseMirror [data-decoration-id]');
        const menuStyle = getComputedStyle(menu);
        const menuRect = menu.getBoundingClientRect();
        const decoRect = deco.getBoundingClientRect();
        return JSON.stringify({
          position: menuStyle.position,
          backgroundColor: menuStyle.backgroundColor,
          zIndex: menuStyle.zIndex,
          menuTop: menuRect.top,
          menuLeft: menuRect.left,
          decoBottom: decoRect.bottom,
          decoLeft: decoRect.left
        });
      })()
    JS
    style = JSON.parse(computed)

    expect(style['position']).to eq('fixed')
    # An opaque theme surface (transparent would be rgba(0, 0, 0, 0)).
    expect(style['backgroundColor']).not_to eq('rgba(0, 0, 0, 0)')
    # The floating bar's declared z-index in note_editor.css is 30; the bar
    # element is detached from the DOM while hidden, so compare against its
    # declared value.
    expect(style['zIndex'].to_i).to be > 30

    # bottom-start placement + 4px offset: the menu hangs below the query,
    # left-aligned with it.
    expect(style['menuTop']).to be_within(20).of(style['decoBottom'] + 4)
    expect(style['menuLeft']).to be_within(5).of(style['decoLeft'])
  end

  # BLOCKER regression (second verification): floating-ui needs a virtual
  # reference WITH contextElement — without it autoUpdate does not observe
  # the scroll ancestors of the editor (the app's inner .main-panel), so
  # scrolling the panel left the menu floating over stale coordinates. The
  # gap between the menu and the /query must stay small while scrolling.
  it 'stays anchored to the query while the inner main panel scrolls' do
    create_stale_anchor_paragraphs
    visit note_path(note)
    editor.click

    # Scroll the LAST (empty) paragraph into view and click it.
    page.execute_script('document.querySelectorAll(".ProseMirror p")[59].scrollIntoView()')
    editor.click
    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu')

    # Scroll the panel UP by 60px while the menu is open: the anchor must
    # move with the scrolled content, so the menu keeps hugging the query.
    page.execute_script("document.querySelector('.main-panel').scrollTop -= 60")

    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
    gap = nil
    loop do
      raise 'timed out waiting for the menu to re-anchor after the panel scroll' if deadline_passed?(deadline)

      gap = page.evaluate_script(<<~JS)
        (() => {
          const menu = document.querySelector('.note-editor__slash-menu');
          const deco = document.querySelector('.ProseMirror [data-decoration-id]');
          if (!menu || !deco) return null;
          const menuRect = menu.getBoundingClientRect();
          const decoRect = deco.getBoundingClientRect();
          return Math.min(Math.abs(menuRect.top - decoRect.bottom), Math.abs(decoRect.top - menuRect.bottom));
        })()
      JS
      break if gap && gap <= 20

      sleep 0.05
    end
    expect(gap).to be <= 20
  end

  # ADVISORY: with a very short viewport the menu must shift and shrink so
  # it stays fully visible (floating-ui shift + size middleware).
  it 'fits inside a short viewport' do
    visit note_path(note)
    editor.click
    page.execute_script('window.resizeTo(800, 413)')
    page.driver.browser.manage.window.resize_to(800, 413)

    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu')

    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
    geometry = nil
    loop do
      raise 'timed out waiting for the menu to fit the short viewport' if deadline_passed?(deadline)

      geometry = page.evaluate_script(<<~JS)
        (() => {
          const menu = document.querySelector('.note-editor__slash-menu');
          const rect = menu.getBoundingClientRect();
          return JSON.stringify({ bottom: rect.bottom, top: rect.top, height: rect.height });
        })()
      JS
      parsed = JSON.parse(geometry)
      break if parsed['bottom'] <= page.evaluate_script('window.innerHeight')

      sleep 0.05
    end
    fitted = JSON.parse(geometry)
    expect(fitted['bottom']).to be <= page.evaluate_script('window.innerHeight')
    # The list must still be usable: the shrunk menu keeps a sane minimum.
    expect(fitted['height']).to be >= 120
  end

  # ADVISORY regressions proposed by the second verification.
  it 're-arms after Escape for a / typed again after Backspace' do
    visit note_path(note)
    editor.click

    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:escape, :backspace)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)

    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu', wait: 2)
  end

  it 're-arms after Escape for a / on another line' do
    visit note_path(note)
    editor.click

    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:escape, :backspace, 'abc', :enter)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)

    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu', wait: 2)
  end

  it 'runs two commands in the same note, each starting from a fresh paragraph' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/h2')
    editor.send_keys('Sec', :enter)
    run_via_enter('/lista')
    editor.send_keys('Item')

    wait_for_stored_state { stored_type_at(1) == 'bulletList' }
    expect(stored_type_at(0)).to eq('heading')
    expect(level_at(0)).to eq(2)
    expect(text_at(0)).to eq('Sec')
    expect(stored_type_at(1)).to eq('bulletList')
    expect(node_at(1).dig('content', 0, 'content', 0, 'content', 0, 'text')).to eq('Item')
  end

  it 'closes on a click on the sidebar header' do
    visit note_path(note)
    editor.click

    editor.send_keys('/h1')
    expect(page).to have_selector('.note-editor__slash-menu')

    find('.sidebar-header').click
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
  end

  it 'runs a command on click without stealing the caret' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu')

    find('[role="option"]', text: 'Bloque de código').click
    wait_for_stored_state { stored_type_at(0) == 'codeBlock' }
    expect(stored_type_at(0)).to eq('codeBlock')
  end

  it 'does not open inside a code block, a heading, a list item, a word or a URL' do
    visit note_path(note)
    editor.click

    editor.send_keys('```', :space, '/cod')
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)
    editor.send_keys(:arrow_down)

    editor.send_keys('/h1')
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:enter)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
    expect(page).to have_selector('.note-editor__document .ProseMirror h1')
    editor.send_keys(' ')
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)

    editor.send_keys(:enter, '- Uno ')
    editor.send_keys('/')
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)
    editor.send_keys(:enter, :enter)

    editor.send_keys('a/b https://x')
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)
  end

  it 'closes when nothing matches and when the caret leaves the /query' do
    visit note_path(note)
    editor.click

    editor.send_keys('/zzz')
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)

    3.times { editor.send_keys(:backspace) }
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys('cod')
    expect(page).to have_selector('[role="option"]', text: 'Bloque de código')

    # Move the caret out of the /query (before the `/`): the menu closes.
    # The plugin keeps a TRUNCATED query while the caret stays inside the
    # match (each ArrowLeft re-filters by the text left of the caret), so
    # the caret must move past the `/` for the menu to close. ArrowLeft is
    # not intercepted by the menu; Home is avoided on purpose (on macOS it
    # scrolls the page instead of moving the caret). The first ArrowLeft
    # after typing is consumed refocusing the editor (observed), so send
    # more than needed — extra lefts at the start of the line are no-ops.
    5.times { editor.send_keys(:arrow_left) }
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 1)
  end

  # PARITY guard: every command driven in sequence through the keyboard; the
  # saved document must be ACCEPTED and stored (a 422 would leave the body
  # unchanged and fail these assertions, and the save status stays Guardado).
  # Each command starts from a fresh empty paragraph below the previous
  # block (Enter) — see the multi-command example above.
  it 'drives every command through the keyboard and the server stores the document' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/h1')
    editor.send_keys('Intro', :enter)
    run_via_enter('/lista')
    editor.send_keys('Punto', :enter, :enter)
    run_via_enter('/tareas')
    editor.send_keys('Tarea', :enter, :enter)
    run_via_enter('/code')
    editor.send_keys('x = 1', :arrow_down)
    run_via_enter('/h2')
    editor.send_keys('Seccion', :enter)
    run_via_enter('/h3')
    editor.send_keys('Detalle', :enter)
    run_via_enter('/texto')
    editor.send_keys('Normal')

    wait_for_stored_state { parity_document_stored? }
    expect(parity_document_stored?).to be(true)
    expect(page).to have_selector('.note-editor__save-status', text: 'Guardado')
  end

  # --- helpers ---------------------------------------------------------------

  # Sixty paragraphs + one trailing empty one, enough to overflow the
  # .main-panel scroll area (the stale-anchor regression drives this).
  def create_stale_anchor_paragraphs
    paragraphs = Array.new(60) do |i|
      { type: 'paragraph', content: [{ type: 'text', text: "Linea #{i + 1} de relleno" }] }
    end
    note.update!(body: { type: 'doc', content: paragraphs + [{ type: 'paragraph' }] })
  end

  def run_via_enter(query)
    editor.send_keys(query)
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:enter)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
  end

  def option_at(index)
    all('[role="option"]')[index]
  end

  # Several updates can queue SEPARATE saves, so waiting for one settled
  # fetch is not enough — this loops (only on real fetches, no fixed sleeps)
  # until the STORED document satisfies the block. The deadline is checked
  # BETWEEN Selenium calls (never with Timeout.timeout, which would
  # interrupt an in-flight driver HTTP request and corrupt the session),
  # and a timeout RAISES — a swallowed timeout here made the following
  # explicit assertions the only real check and corrupted the driver when
  # it fired mid-call.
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

  def stored_type_at(index)
    node_at(index)['type']
  end

  def level_at(index)
    node_at(index).dig('attrs', 'level')
  end

  def text_at(index)
    node_at(index).dig('content', 0, 'text')
  end

  def doc_texts
    walk = lambda do |node, acc|
      acc << node['text'] if node['text']
      node['content']&.each { |child| walk.call(child, acc) }
      acc
    end
    walk.call(body, [])
  end

  def parity_document_stored?
    content = body['content'] || []
    return false unless content.map { |node| node['type'] } ==
                        %w[heading bulletList taskList codeBlock heading heading paragraph]

    parity_heading_stored?(content) && parity_lists_stored?(content) && parity_code_stored?(content)
  end

  def parity_heading_stored?(content)
    content.dig(0, 'attrs', 'level') == 1 && content.dig(0, 'content', 0, 'text') == 'Intro' &&
      content.dig(4, 'attrs', 'level') == 2 && content.dig(4, 'content', 0, 'text') == 'Seccion' &&
      content.dig(5, 'attrs', 'level') == 3 && content.dig(5, 'content', 0, 'text') == 'Detalle'
  end

  def parity_lists_stored?(content)
    content.dig(1, 'content', 0, 'content', 0, 'content', 0, 'text') == 'Punto' &&
      content.dig(2, 'content', 0, 'attrs', 'checked') == false &&
      content.dig(2, 'content', 0, 'content', 0, 'content', 0, 'text') == 'Tarea'
  end

  def parity_code_stored?(content)
    content.dig(3, 'content', 0, 'text') == 'x = 1' && content.dig(6, 'content', 0, 'text') == 'Normal'
  end
end
