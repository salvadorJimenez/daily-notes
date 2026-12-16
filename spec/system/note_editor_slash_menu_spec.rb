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

  it 'opens on / in an empty paragraph, lists the block commands and wires the ARIA contract' do
    visit note_path(note)
    editor.click

    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu[role="listbox"]')
    options = all('[role="option"]')
    expect(options.map(&:text)).to eq(
      ['Título 1', 'Título 2', 'Título 3', 'Lista con viñetas', 'Lista numerada', 'Lista de tareas',
       'Bloque de código', 'Tabla', 'Nota informativa', 'Nota de éxito', 'Nota de advertencia',
       'Nota de error', 'Texto normal']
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
    expect(page).to have_selector('[role="option"]', count: 13)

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
    expect(page).to have_selector('[role="option"]', count: 13)

    editor.send_keys(:arrow_down)
    expect(editor['aria-activedescendant']).to eq(option_at(1)['id'])
    expect(option_at(1)['aria-selected']).to eq('true')

    2.times { editor.send_keys(:arrow_up) } # wraps to the last item
    expect(editor['aria-activedescendant']).to eq(option_at(12)['id'])
    expect(option_at(12)['aria-selected']).to eq('true')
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
    ['/numerada', 'orderedList', nil],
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

  # T4b (owner decision: "Menu inside headings and lists. yes"): the menu
  # now ALSO opens inside headings, bullet items and task items (the
  # command converts the current block there); it still never opens inside
  # a code block (not requested), in the middle of a word (`a/b`) or inside
  # a URL — the trigger rule itself is unchanged.
  it 'opens inside a heading, a bullet item and a task item, never in a code block, a word or a URL' do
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
    editor.send_keys(' /')
    expect(page).to have_selector('.note-editor__slash-menu', wait: 2)
    editor.send_keys(:escape)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)

    editor.send_keys(:enter, '- Uno ')
    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu', wait: 2)
    editor.send_keys(:escape)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
    editor.send_keys(:enter, :enter)

    editor.send_keys('[ ] Tarea ')
    editor.send_keys('/')
    expect(page).to have_selector('.note-editor__slash-menu', wait: 2)
    editor.send_keys(:escape)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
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

  # T4b rule 2: running a command inside a heading/list item/task item
  # CONVERTS THE CURRENT BLOCK with "set" semantics (never a toggle that
  # would undo: /h2 in a level-2 heading keeps it, /lista in a bullet item
  # changes nothing), keeping the text typed before the /query. The space
  # typed before `/` stays — the plugin's query range starts AT the slash.
  [
    ['/h1', 'Plan', '/lista', 'bulletList', nil],
    ['/tareas', 'Comprar', '/h2', 'heading', 2],
    ['/h1', 'Titulo', '/h2', 'heading', 2],
    ['/h2', 'Titulo', '/h2', 'heading', 2],
    ['/tareas', 'Tarea', '/lista', 'bulletList', nil],
    ['/lista', 'Punto', '/tareas', 'taskList', nil],
    ['/h1', 'Titulo', '/texto', 'paragraph', nil],
    ['/lista', 'Punto', '/texto', 'paragraph', nil],
    # V5 (S5): the numbered list converts both ways like the other lists.
    ['/lista', 'Punto', '/numerada', 'orderedList', nil],
    ['/numerada', 'Uno', '/lista', 'bulletList', nil],
    ['/numerada', 'Uno', '/texto', 'paragraph', nil]
  ].each do |start_command, typed, command, node_type, level|
    it "converting a #{start_command} block with '#{typed} #{command}' stores #{node_type}" do
      visit note_path(note)
      editor.click
      install_fetch_tracker

      run_via_enter(start_command)
      editor.send_keys(typed)
      run_command_here(command)

      # The typed text is in the condition too: the freshly prepared start
      # block must never satisfy it before the command actually ran.
      wait_for_stored_state do
        stored_type_at(0) == node_type && (level.nil? || level_at(0) == level) &&
          node_texts_at(0) == "#{typed} "
      end
      expect(stored_type_at(0)).to eq(node_type)
      expect(level_at(0)).to eq(level) if level
      expect(node_texts_at(0)).to eq("#{typed} ")
    end
  end

  it 'converting with /code stores a code block holding PLAIN text (marks stripped)' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    type_bold_text('Hola', %w[bold italic])
    run_command_here('/code')

    wait_for_stored_state { stored_type_at(0) == 'codeBlock' }
    expect(stored_type_at(0)).to eq('codeBlock')
    expect(node_texts_at(0)).to eq('Hola ')
    # The server rejects marks inside a codeBlock, so the stored text node
    # must carry NO marks at all (the schema drops them at the conversion).
    expect(node_marks_at(0)).to eq([])
    expect(node_at(0).dig('content', 0, 'marks')).to be_nil
  end

  # T4b BLOCKER regression (independent verification of the first worker
  # round): the conversion must leave the caret COLLAPSED at the end of
  # the user's text — the /code mark-strip used to select the whole
  # converted block, so the next key typed REPLACED the text (stored "X"
  # instead of "Hola mundo X"). One example per (starting context,
  # command): the selection is captured right after the command (and
  # asserted EMPTY at the end), "X" is typed, and the STORED block must
  # hold the appended text "Hola mundo X" (the space typed before the
  # /query is the documented leftover of the trigger rule).
  [
    ['top-level paragraph', nil],
    ['bullet list item', '/lista'],
    ['heading', '/h1']
  ].each do |context_name, start_command|
    [
      '/h1', '/h2', '/h3', '/lista', '/tareas', '/texto', '/code'
    ].each do |query|
      it "typing after #{query} from a #{context_name} appends, never replaces" do
        visit note_path(note)
        editor.click
        install_fetch_tracker

        run_via_enter(start_command) if start_command
        editor.send_keys('Hola mundo')
        run_command_here(query)

        selection_empty = page.evaluate_script(
          'document.querySelector(".ProseMirror").editor.state.selection.empty'
        )
        editor.send_keys('X')
        # The include keeps the RED failure informative when the typed X
        # REPLACED the text (stored "X"): the wait settles either way and
        # the equality below fails with both values shown.
        wait_for_stored_state { node_texts_at(0).include?('X') }
        expect(node_texts_at(0)).to eq('Hola mundo X')
        expect(selection_empty).to be(true)
      end
    end
  end

  it 'typing after /code from a task item appends, never replaces' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/tareas')
    editor.send_keys('Hola mundo')
    run_command_here('/code')

    selection_empty = page.evaluate_script(
      'document.querySelector(".ProseMirror").editor.state.selection.empty'
    )
    editor.send_keys('X')
    wait_for_stored_state { node_texts_at(0).include?('X') }
    expect(node_texts_at(0)).to eq('Hola mundo X')
    expect(selection_empty).to be(true)
  end

  # PARITY guard (T4): every command driven in sequence through the
  # keyboard from fresh top-level paragraphs; the saved document must be
  # ACCEPTED and stored (a 422 would leave the body unchanged and fail
  # these assertions, and the save status stays Guardado).
  it 'drives every command through the keyboard and the server stores the document' do
    visit note_path(note)
    editor.click
    install_fetch_tracker

    run_via_enter('/h1')
    editor.send_keys('Intro', :enter)
    run_via_enter('/lista')
    editor.send_keys('Punto', :enter, :enter)
    run_via_enter('/numerada')
    editor.send_keys('Numero', :enter, :enter)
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

  # T4b rule 3 (PARITY): from EVERY allowed starting block (top-level
  # paragraph, heading level 1, bullet list item, task item — each holding
  # some bold text) every one of the 7 commands must end in a shape the
  # server validator accepts: the STORED Note#body is asserted (a rejected
  # save would leave the old body and fail), the typed text is kept (minus
  # the /query), the bold mark survives everywhere EXCEPT a code block
  # (plain text only), and the save was accepted (no "No se pudo guardar").
  # One example per starting block; the seven commands run in sequence,
  # each from its own freshly prepared block.
  [
    ['top-level paragraph', nil],
    ['heading level 1', '/h1'],
    ['bullet list item', '/lista'],
    ['task item', '/tareas']
  ].each do |start_name, start_command|
    it "stores every command applied from a #{start_name} with bold text (parity)" do
      visit note_path(note)
      editor.click
      install_fetch_tracker

      parity_commands.each_with_index do |(query, node_type, level), index|
        run_via_enter(start_command) if start_command
        type_bold_text('Hola')
        # The bold mark must be in the STORED document before the command
        # runs: the command's conversion (or a later save) could otherwise
        # race the debounced save of the typing itself.
        wait_for_stored_state { node_marks_at(index) == ['bold'] }
        run_command_here(query)

        wait_for_stored_state do
          stored_type_at(index) == node_type && (level.nil? || level_at(index) == level) &&
            node_texts_at(index) == 'Hola '
        end
        expect(stored_type_at(index)).to eq(node_type)
        expect(level_at(index)).to eq(level) if level
        expect(node_texts_at(index)).to eq('Hola ')
        expect(node_marks_at(index)).to eq(node_type == 'codeBlock' ? [] : ['bold'])

        move_below_last_result(node_type)
      end

      # The last save was ACCEPTED: stored above, status not the error one.
      expect(page).to have_selector('.note-editor__save-status', text: 'Guardado')
      expect(page).to have_no_selector('.note-editor__save-status--error')
    end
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

  # Types `text` and marks it deterministically: the marks are set through
  # the editor's own API over the just-typed range (the floating bar's
  # click proved flaky mid-sequence, and the bar UI itself is already
  # covered by the formatting spec — the parity focus here is the
  # conversion). The caret is left collapsed right after the marked text.
  def type_bold_text(text, marks = %w[bold])
    editor.send_keys(text)
    mark_calls = marks.map { |mark| ".setMark('#{mark}')" }.join
    page.execute_script(<<~JS)
      (() => {
        const ed = document.querySelector('.ProseMirror').editor;
        const end = ed.state.selection.$from.pos;
        ed.chain().setTextSelection({ from: end - #{text.length}, to: end })#{mark_calls}
          .setTextSelection(end).run();
      })()
    JS
  end

  # Runs a slash command on the block the caret is in: a space + the query
  # typed at the caret (the space satisfies the trigger rule), then Enter.
  def run_command_here(query)
    editor.send_keys(" #{query}")
    expect(page).to have_selector('.note-editor__slash-menu')
    editor.send_keys(:enter)
    expect(page).to have_no_selector('.note-editor__slash-menu', wait: 2)
  end

  # Leaves the caret in a fresh empty paragraph below the converted block
  # so the next parity iteration starts from a known block: everything but
  # a code block converts back to a plain paragraph via /texto (set
  # semantics), then Enter splits. Enter inside a code block would insert
  # a newline instead of splitting, so ArrowDown leaves it (code is the
  # LAST parity command, nothing follows).
  def move_below_last_result(node_type)
    if node_type == 'codeBlock'
      editor.send_keys(:arrow_down)
    else
      run_command_here('/texto')
      editor.send_keys(:enter)
    end
  end

  # All inline text of one top-level block, in order.
  def node_texts_at(index)
    texts = []
    collect = lambda do |node|
      texts << node['text'] if node['text']
      node['content']&.each { |child| collect.call(child) }
    end
    collect.call(node_at(index))
    texts.join
  end

  # The distinct mark types inside one top-level block.
  def node_marks_at(index)
    marks = []
    collect = lambda do |node|
      node['marks']&.each { |mark| marks << mark['type'] }
      node['content']&.each { |child| collect.call(child) }
    end
    collect.call(node_at(index))
    marks.uniq
  end

  def parity_commands
    [
      ['/h1', 'heading', 1], ['/h2', 'heading', 2], ['/h3', 'heading', 3],
      ['/lista', 'bulletList', nil], ['/numerada', 'orderedList', nil], ['/tareas', 'taskList', nil],
      ['/texto', 'paragraph', nil], ['/code', 'codeBlock', nil]
    ]
  end

  def parity_document_stored?
    content = body['content'] || []
    return false unless content.map { |node| node['type'] } ==
                        %w[heading bulletList orderedList taskList codeBlock heading heading paragraph]

    parity_heading_stored?(content) && parity_lists_stored?(content) && parity_code_stored?(content)
  end

  def parity_heading_stored?(content)
    content.dig(0, 'attrs', 'level') == 1 && content.dig(0, 'content', 0, 'text') == 'Intro' &&
      content.dig(5, 'attrs', 'level') == 2 && content.dig(5, 'content', 0, 'text') == 'Seccion' &&
      content.dig(6, 'attrs', 'level') == 3 && content.dig(6, 'content', 0, 'text') == 'Detalle'
  end

  def parity_lists_stored?(content)
    content.dig(1, 'content', 0, 'content', 0, 'content', 0, 'text') == 'Punto' &&
      content.dig(2, 'attrs') == { 'start' => 1, 'type' => nil } &&
      content.dig(2, 'content', 0, 'content', 0, 'content', 0, 'text') == 'Numero' &&
      content.dig(3, 'content', 0, 'attrs', 'checked') == false &&
      content.dig(3, 'content', 0, 'content', 0, 'content', 0, 'text') == 'Tarea'
  end

  def parity_code_stored?(content)
    content.dig(4, 'content', 0, 'text') == 'x = 1' && content.dig(7, 'content', 0, 'text') == 'Normal'
  end
end
