# frozen_string_literal: true

require 'rails_helper'

# WU2 app-shell (spec: app-shell): GET / is the persistent sidebar shell's
# entry point. Real note content (notes#show) arrives in WU3 — this PR only
# covers the sidebar's NOTAS rendering and the main panel's empty state.
# TABLEROS coverage lives in spec/requests/boards_spec.rb (boards-core
# WU2 replaced the placeholder this file originally covered here).
RSpec.describe 'Notes', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  describe 'GET / with no folders (spec: Main panel shows an empty state with nothing selected)' do
    it 'renders an empty NOTAS section' do
      get root_path

      expect(response.body).to include('sidebar-section notas')
      expect(response.body).to include('NOTAS')
      expect(response.body).not_to include('folder__name')
    end

    it 'renders the centered main-panel empty state' do
      get root_path

      expect(response.body).to include('main-panel__empty')
      expect(response.body).to include('Selecciona una nota o un tablero')
    end
  end

  # TABLEROS empty-placeholder coverage moved: boards-core WU2 (spec:
  # app-shell "TABLEROS renders the real Board list", a MODIFIED
  # requirement superseding the old static placeholder) replaced the
  # placeholder with the real Board list — see spec/requests/boards_spec.rb
  # "GET / — TABLEROS".

  describe 'GET / — NOTAS folder/note tree (spec: NOTAS renders the real Folder→Note tree)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note1) { create(:note, folder: folder, title: 'Nota uno') }
    let!(:note2) { create(:note, folder: folder, title: 'Nota dos') }

    it 'renders the folder name and its notes (eager-rendered; visibility is CSS/JS-only)' do
      get root_path

      expect(response.body).to include('Trabajo')
      expect(response.body).to include('Nota uno')
      expect(response.body).to include('Nota dos')
    end

    it 'renders the folder row collapsed by default' do
      get root_path

      # WU5 (notes-crud) adds an `id="folder_<id>"` attribute ahead of
      # `class` on the row (spec: notes-crud rename/delete turbo_stream
      # targeting) — attribute order is not the behavior under test, so the
      # regex no longer anchors on `class` coming first.
      expect(response.body).to match(/<li[^>]*class="folder collapsed"[^>]*>[\s\S]*?Trabajo/)
    end

    it 'does not N+1 query notes across multiple folders (Bullet raises on regression)' do
      other_folder = create(:folder, user: user, name: 'Personal')
      create(:note, folder: other_folder, title: 'Otra nota')

      expect { get root_path }.not_to raise_error
    end
  end

  # continuous-editor T7b (S5): the note page renders ONLY the continuous
  # editor — the old block rows are no longer rendered, even though the
  # blocks stay in the database until the discard step (T7e/S8).
  describe 'GET /notes/:id (spec: note-editor, continuous-editor)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto', font_family: :serif) }
    let!(:heading) { create(:block, :heading, note: note, position: 1) }
    let!(:paragraph) { create(:block, :paragraph, note: note, position: 0) }

    it 'renders no old block content, and keeps the blocks in the database' do
      get note_path(note)

      expect(response.body).not_to include(paragraph.content['text'])
      expect(response.body).not_to include(heading.content['text'])
      expect(note.blocks.count).to eq(2)
    end

    it "applies the note's font_family" do
      get note_path(note)

      expect(response.body).to include('note-editor--serif')
    end

    it "renders the note's title" do
      get note_path(note)

      expect(response.body).to include('Plan de proyecto')
    end
  end

  # T4/S5 (odd/tasks/notes-sidebar-improvements.md): the server decides the
  # sidebar's open state per request — the current note's folder renders
  # expanded (no `collapsed` class, matching chevron state), every other
  # folder keeps the collapsed-by-default render.
  describe 'GET /notes/:id — sidebar keeps the current note\'s folder open (S5)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }
    let!(:other_folder) { create(:folder, user: user, name: 'Personal') }

    # The folder <li> nests note <li>s inside itself, so a single regex can't
    # span the whole row; instead slice from the folder's own <li ...> up to
    # its name — that segment always contains the header's chevron spans.
    def folder_header(body, folder_id, name)
      start_index = body.index("<li id=\"folder_#{folder_id}\"")
      body[start_index...body.index(name, start_index)]
    end

    it "renders the current note's folder expanded with the matching chevron state" do
      get note_path(note)

      expect(response.body).to include(%(<li id="folder_#{folder.id}" class="folder" data-controller=))
      open_header = folder_header(response.body, folder.id, 'Trabajo')
      expect(open_header).to include('chevronRight" class="hidden"')
      expect(open_header).not_to include('chevronDown" class="hidden"')
    end

    it 'renders every other folder collapsed by default' do
      get note_path(note)

      expect(response.body).to include(%(<li id="folder_#{other_folder.id}" class="folder collapsed" data-controller=))
      closed_header = folder_header(response.body, other_folder.id, 'Personal')
      expect(closed_header).to include('chevronDown" class="hidden"')
      expect(closed_header).not_to include('chevronRight" class="hidden"')
    end
  end

  describe 'GET /notes/:id for another user\'s note (spec: notes-data-model "User-scoped data access")' do
    let!(:other_note) do
      other_folder = create(:folder, name: 'Ajena')
      create(:note, folder: other_folder, title: 'Secreto')
    end

    it 'returns 404, not the other user\'s note (current_user.notes.find scoped lookup)' do
      get note_path(other_note)

      expect(response).to have_http_status(:not_found)
    end

    it 'logs the denied lookup' do
      allow(Log).to receive(:warn)

      get note_path(other_note)

      expect(Log).to have_received(:warn).with('record not found', message: anything, path: anything)
    end
  end

  describe 'POST /folders/:id/notes (spec: notes-crud "Inline note creation inside a folder")' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }

    it 'creates a blank "Sin título" note inside the folder' do
      expect do
        post folder_notes_path(folder)
      end.to change { folder.notes.count }.by(1)

      expect(folder.notes.last.title).to eq('Sin título')
    end

    # S17 (notes-sidebar-improvements): the new note must become the OPEN note.
    # The sidebar highlight is derived from the URL, so creation redirects to
    # the note instead of streaming the editor into #main-panel (which left the
    # URL on the previous note: the old row stayed highlighted and the new one
    # never was).
    it 'redirects to the new note so the URL, the editor and the sidebar all point at it' do
      post folder_notes_path(folder)

      new_note = folder.notes.order(:id).last
      expect(response).to redirect_to(note_path(new_note))
    end

    it 'shows the new note as the open one in the sidebar and keeps its folder open' do
      other = create(:note, folder: folder, title: 'Anterior')
      get note_path(other)

      post folder_notes_path(folder)
      follow_redirect!

      new_note = folder.notes.order(:id).last
      new_link = response.body[/<a [^>]*href="#{Regexp.escape(note_path(new_note))}"[^>]*>/]
      old_link = response.body[/<a [^>]*href="#{Regexp.escape(note_path(other))}"[^>]*>/]
      expect(new_link).to include('aria-current="page"')
      expect(old_link).not_to include('aria-current')
      expect(response.body).to include("id=\"#{ActionView::RecordIdentifier.dom_id(folder)}\" class=\"folder\"")
    end

    it 'renders the inline-edit-controlled row and title markup (regression: Stimulus identifier typo)' do
      post folder_notes_path(folder)
      follow_redirect!

      expect(response.body).to include('data-controller="inline-edit"')
    end
  end

  describe 'PATCH /notes/:id (spec: notes-crud "Renaming a note via context menu")' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Sin título') }

    it "updates the note's title" do
      patch note_path(note), params: { note: { title: 'Plan Q3' } }

      expect(note.reload.title).to eq('Plan Q3')
      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('Plan Q3')
    end

    it "answers the note's new version, which the title field keeps the saved title with" do
      patch note_path(note), params: { note: { title: 'Plan Q3' } }, as: :json

      expect(response.headers['X-Note-Version']).to eq(note.reload.updated_at.strftime('%s%6N'))
    end

    def rename_expecting(title, *expected)
      patch note_path(note), params: { note: { title: title }, expected_titles: expected }, as: :json
    end

    it 'applies the title while the note holds an expected one, or already this one' do
      rename_expecting('Plan Q3', 'Otro', 'Sin título')
      rename_expecting('Plan Q3', 'Sin título')

      expect(response).to have_http_status(:ok)
      expect(note.reload.title).to eq('Plan Q3')
    end

    it 'answers 409 and changes nothing when the note holds a title that was not expected' do
      expect { rename_expecting('Plan Q3', 'Otro') }.not_to(change { note.reload.attributes })

      expect(response).to have_http_status(:conflict)
    end

    it 'renders the inline-edit-controlled markup (regression: Stimulus identifier typo)' do
      patch note_path(note), params: { note: { title: 'Plan Q3' } }

      expect(response.body).to include('data-controller="inline-edit"')
    end

    it 'falls back to "Sin título" when renamed with a blank title (before_validation fires on update too)' do
      patch note_path(note), params: { note: { title: '' } }

      expect(note.reload.title).to eq('Sin título')
      expect(response.body).to include('Sin título')
    end
  end

  # continuous-editor T1/S7: the editor autosaves the ONE continuous
  # document on `notes.body` through the SAME `PATCH /notes/:id` endpoint
  # (same authorization as the title: `set_note` scopes to
  # `current_user.notes`, so another user's note is a 404, never a leak).
  # The payload is JSON (`{note: {body: {type: 'doc', content: [...]}}}`),
  # exactly what editor_controller.js sends.
  describe 'PATCH /notes/:id — body document (continuous-editor T1/S7)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }

    def document
      { 'type' => 'doc',
        'content' => [{ 'type' => 'paragraph',
                        'content' => [{ 'type' => 'text', 'text' => 'Hola mundo' }] }] }
    end

    def patch_body(note, body)
      patch note_path(note), params: { note: { body: body }, base_version: note.reload.body_version }.to_json,
                             headers: { 'CONTENT_TYPE' => 'application/json' }
    end

    it 'stores a valid document body on the current user\'s own note and answers 204 with no body' do
      patch_body(note, document)

      # visual-improvements V2: the editor ignores the response, so a
      # body-only autosave answers an empty 204 (no turbo_stream HTML).
      expect(response).to have_http_status(:no_content)
      expect(response.body).to be_empty
      expect(note.reload.body).to eq(document)
    end

    # visual-improvements V2: per-user throttle on the autosave endpoint
    # (the test cache is a null store, so these examples swap in a real one).
    describe 'autosave rate limit' do
      let(:limit) { NotesController::BODY_SAVES_PER_MINUTE }

      before { allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new) }

      it 'accepts the allowed number of saves in a minute and answers 429 with Retry-After after that' do
        limit.times { patch_body(note, document) }
        expect(response).to have_http_status(:no_content)

        patch_body(note, document)

        expect(response).to have_http_status(:too_many_requests)
        expect(response.headers['Retry-After'].to_i).to be_between(1, 60)
      end

      it 'does not store anything from a throttled request' do
        limit.times { patch_body(note, document) }
        throttled = { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph',
                                                       'content' => [{ 'type' => 'text', 'text' => 'no' }] }] }

        patch_body(note, throttled)

        expect(response).to have_http_status(:too_many_requests)
        expect(note.reload.body).to eq(document)
      end

      it 'counts per user: another account is not throttled by this one' do
        limit.times { patch_body(note, document) }
        other = create(:user, :confirmed, password: password, password_confirmation: password)
        other_note = create(:note, folder: create(:folder, user: other))

        delete destroy_user_session_path
        post user_session_path, params: { user: { email: other.email, password: password } }
        patch note_path(other_note), params: { note: { body: document }, base_version: 1 }.to_json,
                                     headers: { 'CONTENT_TYPE' => 'application/json' }

        expect(response).to have_http_status(:no_content)
      end

      it 'never throttles title renames (only body saves count)' do
        limit.times { patch_body(note, document) }

        patch note_path(note), params: { note: { title: 'Nuevo' } }

        expect(response).to have_http_status(:ok)
        expect(note.reload.title).to eq('Nuevo')
      end
    end

    it 'keeps title-and-body PATCHs working on the same endpoint' do
      patch note_path(note), params: { note: { title: 'Plan Q3', body: document }, base_version: 1 }.to_json,
                             headers: { 'CONTENT_TYPE' => 'application/json' }

      expect(response).to have_http_status(:ok)
      expect(note.reload.title).to eq('Plan Q3')
      expect(note.reload.body).to eq(document)
    end

    # Every shape the editor can produce through the formatting bar (T2b) must be
    # accepted and stored exactly as sent.
    {
      'the empty document with one empty paragraph' =>
        { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph' }] },
      'bold, italic and strike on one text node' =>
        { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph', 'content' => [
          { 'type' => 'text', 'text' => 'Hola',
            'marks' => [{ 'type' => 'bold' }, { 'type' => 'italic' }, { 'type' => 'strike' }] }
        ] }] },
      'headings of level 1, 2 and 3' =>
        { 'type' => 'doc', 'content' => [1, 2, 3].map do |level|
          { 'type' => 'heading', 'attrs' => { 'level' => level },
            'content' => [{ 'type' => 'text', 'text' => "T#{level}" }] }
        end },
      'text, a hard break, then more text' =>
        { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph', 'content' => [
          { 'type' => 'text', 'text' => 'uno' }, { 'type' => 'hardBreak' },
          { 'type' => 'text', 'text' => 'dos' }
        ] }] },
      # T3 (S4, S6): the flat lists, the checklist and the code block — stored
      # EXACTLY as editor_controller.js serializes them (attrs always present
      # on taskItem/codeBlock, an EMPTY code block without a `content` key).
      'a bullet list of flat items' =>
        { 'type' => 'doc', 'content' => [
          { 'type' => 'bulletList', 'content' => %w[Uno Dos].map do |text|
            { 'type' => 'listItem', 'content' => [
              { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => text }] }
            ] }
          end }
        ] },
      'a checklist with one checked item' =>
        { 'type' => 'doc', 'content' => [
          { 'type' => 'taskList', 'content' => [
            { 'type' => 'taskItem', 'attrs' => { 'checked' => true },
              'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'Comprar' }] }] }
          ] }
        ] },
      'an empty task item' =>
        { 'type' => 'doc', 'content' => [
          { 'type' => 'taskList', 'content' => [
            { 'type' => 'taskItem', 'attrs' => { 'checked' => false }, 'content' => [{ 'type' => 'paragraph' }] }
          ] }
        ] },
      'a code block with a language and verbatim text' =>
        { 'type' => 'doc', 'content' => [
          { 'type' => 'codeBlock', 'attrs' => { 'language' => 'ruby' },
            'content' => [{ 'type' => 'text', 'text' => "def uno\n  dos\nend" }] }
        ] },
      'the EMPTY code block exactly as the editor serializes it' =>
        { 'type' => 'doc', 'content' => [{ 'type' => 'codeBlock', 'attrs' => { 'language' => nil } }] }
    }.each do |label, editor_document|
      it "stores #{label} exactly as the editor sends it" do
        patch_body(note, editor_document)

        expect(response).to have_http_status(:no_content)
        expect(note.reload.body).to eq(editor_document)
      end
    end

    # T3 (S4, S6): every rejected shape answers 422 and leaves the stored note
    # unchanged — the same loop the "stores ... exactly" map above uses, in
    # reverse.
    {
      'a listItem with text directly inside' => [
        { 'type' => 'bulletList', 'content' => [{ 'type' => 'listItem', 'content' => [
          { 'type' => 'text', 'text' => 'x' }
        ] }] }
      ],
      'a nested bulletList inside a listItem' => [
        { 'type' => 'bulletList', 'content' => [{ 'type' => 'listItem', 'content' => [
          { 'type' => 'paragraph', 'content' => [] },
          { 'type' => 'bulletList', 'content' => [] }
        ] }] }
      ],
      'an orderedList' => [{ 'type' => 'orderedList', 'content' => [] }],
      'a taskItem with checked "yes"' => [
        { 'type' => 'taskList', 'content' => [{ 'type' => 'taskItem', 'content' => [
          { 'type' => 'paragraph', 'content' => [] }
        ], 'attrs' => { 'checked' => 'yes' } }] }
      ],
      'a codeBlock containing a paragraph' => [
        { 'type' => 'codeBlock', 'attrs' => { 'language' => nil }, 'content' => [{ 'type' => 'paragraph' }] }
      ],
      'a codeBlock text with marks' => [
        { 'type' => 'codeBlock', 'attrs' => { 'language' => nil }, 'content' => [
          { 'type' => 'text', 'text' => 'x', 'marks' => [{ 'type' => 'bold' }] }
        ] }
      ],
      'a codeBlock language with spaces' => [{ 'type' => 'codeBlock', 'attrs' => { 'language' => 'ruby 2' } }],
      'a bulletList directly inside a paragraph' => [
        { 'type' => 'paragraph', 'content' => [{ 'type' => 'bulletList', 'content' => [] }] }
      ]
    }.each do |label, invalid_content|
      it "rejects #{label} with 422 and leaves the note unchanged" do
        original_body = note.body

        patch_body(note, { 'type' => 'doc', 'content' => invalid_content })

        expect(response).to have_http_status(:unprocessable_content)
        expect(note.reload.body).to eq(original_body)
      end
    end

    # T5a (S4): the table shapes, stored EXACTLY as editor.getJSON()
    # serializes them (attrs always present on cells, an empty cell
    # paragraph without a `content` key), and every hand-crafted table
    # shape the editor cannot produce, rejected with 422. The builders are
    # lambdas: the maps below are evaluated in the example-group scope,
    # where instance helper methods are not available.
    cell_attrs = { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil }.freeze

    cell_paragraph = lambda do |text = nil|
      text ? { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => text }] } : { 'type' => 'paragraph' }
    end

    header_cell = lambda do |text = nil|
      { 'type' => 'tableHeader', 'attrs' => cell_attrs, 'content' => [cell_paragraph.call(text)] }
    end

    body_cell = lambda do |text = nil, attrs = cell_attrs|
      { 'type' => 'tableCell', 'attrs' => attrs, 'content' => [cell_paragraph.call(text)] }
    end

    stored_table_row = ->(*cells) { { 'type' => 'tableRow', 'content' => cells } }

    stored_table = ->(*rows) { { 'type' => 'table', 'content' => rows } }

    it 'stores a 3x3 table with a header row exactly as the editor serializes it' do
      editor_document = { 'type' => 'doc', 'content' => [
        stored_table.call(
          stored_table_row.call(header_cell.call, header_cell.call, header_cell.call),
          stored_table_row.call(body_cell.call, body_cell.call, body_cell.call),
          stored_table_row.call(body_cell.call, body_cell.call, body_cell.call)
        ),
        { 'type' => 'paragraph' }
      ] }

      patch_body(note, editor_document)

      expect(response).to have_http_status(:no_content)
      expect(note.reload.body).to eq(editor_document)
    end

    it 'stores a table with spans, a colwidth array, cell text and a two-paragraph cell' do
      editor_document = { 'type' => 'doc', 'content' => [
        stored_table.call(
          stored_table_row.call(header_cell.call('Uno'), header_cell.call('Dos')),
          stored_table_row.call(body_cell.call('Ancho', cell_attrs.merge('colspan' => 2, 'colwidth' => [120, 130]))),
          stored_table_row.call(
            body_cell.call(nil, cell_attrs.merge('rowspan' => 2)),
            { 'type' => 'tableCell', 'attrs' => cell_attrs,
              'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'a' }] },
                            { 'type' => 'paragraph' }] }
          )
        )
      ] }

      patch_body(note, editor_document)

      expect(response).to have_http_status(:no_content)
      expect(note.reload.body).to eq(editor_document)
    end

    bad_cell = lambda do |children = nil|
      { 'type' => 'tableCell', 'attrs' => cell_attrs, 'content' => children || [{ 'type' => 'paragraph' }] }
    end
    cell_holding = ->(children = nil) { stored_table.call(stored_table_row.call(bad_cell.call(children))) }
    span_bad = lambda do |overrides|
      stored_table.call(stored_table_row.call(body_cell.call(nil, cell_attrs.merge(overrides))))
    end

    {
      'a table with text directly inside' => [stored_table.call({ 'type' => 'text', 'text' => 'x' })],
      'a row holding a paragraph' => [stored_table.call(stored_table_row.call({ 'type' => 'paragraph' }))],
      'a cell holding a list' => [cell_holding.call([{ 'type' => 'bulletList', 'content' => [] }])],
      'a cell holding a heading' => [cell_holding.call(
        [{ 'type' => 'heading', 'attrs' => { 'level' => 1 }, 'content' => [] }]
      )],
      'a cell holding bare text' => [cell_holding.call([{ 'type' => 'text', 'text' => 'x' }])],
      'a cell holding a code block' => [cell_holding.call(
        [{ 'type' => 'codeBlock', 'attrs' => { 'language' => nil } }]
      )],
      'an empty table' => [stored_table.call],
      'a row without cells' => [stored_table.call({ 'type' => 'tableRow', 'content' => [] })],
      'a cell without a paragraph' => [cell_holding.call([])],
      'a table inside a cell' => [cell_holding.call(
        [stored_table.call(stored_table_row.call(body_cell.call))]
      )],
      'a table inside a list item' => [
        { 'type' => 'bulletList', 'content' => [
          { 'type' => 'listItem', 'content' => [{ 'type' => 'paragraph' },
                                                stored_table.call(stored_table_row.call(body_cell.call))] }
        ] }
      ],
      'a cell with colspan 0' => [span_bad.call('colspan' => 0)],
      'a cell with colspan "2"' => [span_bad.call('colspan' => '2')],
      'a cell with colspan 1.5' => [span_bad.call('colspan' => 1.5)],
      'a cell with rowspan 51' => [span_bad.call('rowspan' => 51)],
      'a cell with colwidth ["a"]' => [span_bad.call('colwidth' => ['a'])],
      'a cell with a colwidth entry over the cap' => [span_bad.call('colwidth' => [4001])],
      'a cell with extra attr keys' => [span_bad.call('align' => 'left')],
      'a cell without the attrs key' => [stored_table.call(stored_table_row.call(
                                                             { 'type' => 'tableCell',
                                                               'content' => [{ 'type' => 'paragraph' }] }
                                                           ))],
      'marks on a table cell' => [stored_table.call(stored_table_row.call(
                                                      bad_cell.call.merge('marks' => [])
                                                    ))]
    }.each do |label, invalid_content|
      it "rejects #{label} with 422 and leaves the note unchanged" do
        original_body = note.body

        patch_body(note, { 'type' => 'doc', 'content' => invalid_content })

        expect(response).to have_http_status(:unprocessable_content)
        expect(note.reload.body).to eq(original_body)
      end
    end

    it 'answers 400, not 500, when the note param is not a hash' do
      patch note_path(note), params: { note: 'foo' }

      expect(response).to have_http_status(:bad_request)
    end

    it 'treats a blank title sent together with a body exactly like the title-only path' do
      patch note_path(note), params: { note: { title: '', body: document }, base_version: 1 }.to_json,
                             headers: { 'CONTENT_TYPE' => 'application/json' }

      expect(response).to have_http_status(:ok)
      expect(note.reload.title).to eq('Sin título')
      expect(note.reload.body).to eq(document)
    end

    it 'rejects a non-scalar title sent together with a body and leaves the note unchanged' do
      before = [note.title, note.body]

      patch note_path(note), params: { note: { title: ['x'], body: document } }.to_json,
                             headers: { 'CONTENT_TYPE' => 'application/json' }

      expect(response).to have_http_status(:bad_request)
      expect([note.reload.title, note.body]).to eq(before)
    end

    it 'still updates the title on a title-only PATCH (existing behavior intact)' do
      patch note_path(note), params: { note: { title: 'Plan Q3' } }

      expect(note.reload.title).to eq('Plan Q3')
      expect(note.reload.body).to eq({ 'type' => 'doc', 'content' => [] })
    end

    it 'rejects an invalid document with 422 and leaves the stored note unchanged' do
      original_title = note.title
      original_body = note.body

      patch_body(note, { 'type' => 'blockquote', 'content' => [] })

      expect(response).to have_http_status(:unprocessable_content)
      expect(note.reload.title).to eq(original_title)
      expect(note.reload.body).to eq(original_body)
    end

    it 'rejects an invalid document with 422 and never touches the note\'s blocks' do
      create(:block, :paragraph, note: note)

      expect do
        patch_body(note, { 'type' => 'doc', 'content' => 'no-array' })
      end.not_to(change { note.blocks.count })

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'returns 404 for another user\'s note and leaves it unchanged (same as every note action)' do
      other_note = create(:note, folder: create(:folder, name: 'Ajena'), title: 'Secreto')

      patch_body(other_note, document)

      expect(response).to have_http_status(:not_found)
      expect(other_note.reload.title).to eq('Secreto')
      expect(other_note.reload.body).to eq({ 'type' => 'doc', 'content' => [] })
    end
  end

  describe 'GET /notes/:id/confirm_delete (spec: notes-crud "Deleting a note shows plain copy")' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan Q3') }

    it 'renders the plain leaf-item copy (a note has no children)' do
      get confirm_delete_note_path(note)

      expect(response.body).to include('Esta acción no se puede deshacer.')
    end

    it 'wraps the dialog in the delete-dialog turbo frame (regression: missing frame wrapper)' do
      get confirm_delete_note_path(note)

      expect(response.body).to include('turbo-frame id="delete-dialog"')
    end
  end

  describe 'DELETE /notes/:id (spec: notes-crud "Confirmed delete cascades correctly")' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan Q3') }

    before { create(:block, :paragraph, note: note) }

    it 'destroys the note and its blocks' do
      expect do
        delete note_path(note)
      end.to change(Note, :count).by(-1).and change(Block, :count).by(-1)

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('action="remove"')
    end
  end

  describe 'error handling on write failures (BLOCKER: no rescue/observability on create!/update!/destroy!)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan Q3') }

    it 'redirects with an alert and logs when note creation fails at the DB level' do
      allow_any_instance_of(Note).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      post folder_notes_path(folder)

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end

    it 'redirects with an alert and logs when note rename fails at the DB level' do
      allow_any_instance_of(Note).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      patch note_path(note), params: { note: { title: 'Plan Q3 v2' } }

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end

    it 'redirects with an alert and logs when note deletion fails at the DB level' do
      allow_any_instance_of(Note).to receive(:destroy!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      delete note_path(note)

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
      expect(Note.exists?(note.id)).to be(true)
    end

    # CRITICAL fix (shared with TasksController/FoldersController): see
    # folders_spec.rb's equivalent test and
    # WriteFailureHandling#handle_write_failure.
    it 're-renders the delete-dialog frame in place with a non-2xx status when frame-scoped, instead of redirecting' do
      allow_any_instance_of(Note).to receive(:destroy!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      delete note_path(note), headers: { 'Turbo-Frame' => 'delete-dialog' }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response).not_to be_redirect
      expect(response.body).to include('turbo-frame id="delete-dialog"')
      expect(Note.exists?(note.id)).to be(true)
    end
  end

  describe 'cross-user authorization for notes-crud actions (spec: notes-data-model "User-scoped data access")' do
    let!(:other_folder) { create(:folder, name: 'Ajena') }
    let!(:other_note) { create(:note, folder: other_folder, title: 'Secreto') }

    it 'returns 404 creating a note inside another user\'s folder' do
      expect do
        post folder_notes_path(other_folder)
      end.not_to(change { other_folder.notes.count })

      expect(response).to have_http_status(:not_found)
    end

    it 'returns 404 renaming another user\'s note' do
      patch note_path(other_note), params: { note: { title: 'Hijacked' } }

      expect(response).to have_http_status(:not_found)
      expect(other_note.reload.title).not_to eq('Hijacked')
    end

    it 'returns 404 viewing another user\'s delete confirmation' do
      get confirm_delete_note_path(other_note)

      expect(response).to have_http_status(:not_found)
    end

    it 'returns 404 destroying another user\'s note, and does not destroy it' do
      expect do
        delete note_path(other_note)
      end.not_to change(Note, :count)

      expect(response).to have_http_status(:not_found)
    end
  end

  # notes-sidebar-improvements T5/S4: "No volver a preguntar" — the shared
  # delete dialog offers the opt-out ONLY when the thing being deleted is a
  # Note; folders/boards/columns/tasks keep asking unconditionally.
  describe 'GET /notes/:id/confirm_delete — "No volver a preguntar" checkbox (S4)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan Q3') }

    it 'renders the checkbox inside the delete form for a note' do
      get confirm_delete_note_path(note)

      expect(response.body).to include('No volver a preguntar')
      expect(response.body).to match(/<input[^>]*name="skip_confirmation"[^>]*value="1"[^>]*form="delete-dialog-form"/)
      expect(response.body).to match(/<form[^>]*id="delete-dialog-form"[^>]*action="#{Regexp.escape(note_path(note))}"/)
    end

    it 'does not render the checkbox in the FOLDER delete dialog' do
      get confirm_delete_folder_path(folder)

      expect(response.body).not_to include('No volver a preguntar')
      expect(response.body).not_to include('name="skip_confirmation"')
    end

    it 'does not render the checkbox in the BOARD delete dialog' do
      board = create(:board, user: user)

      get confirm_delete_board_path(board)

      expect(response.body).not_to include('No volver a preguntar')
      expect(response.body).not_to include('name="skip_confirmation"')
    end

    it 'does not render the checkbox in the COLUMN delete dialog' do
      board = create(:board, user: user)
      column = create(:column, board: board)

      get confirm_delete_column_path(column)

      expect(response.body).not_to include('No volver a preguntar')
      expect(response.body).not_to include('name="skip_confirmation"')
    end

    it 'does not render the checkbox in the TASK delete dialog' do
      board = create(:board, user: user)
      column = create(:column, board: board)
      task = create(:task, column: column)

      get confirm_delete_task_path(task)

      expect(response.body).not_to include('No volver a preguntar')
      expect(response.body).not_to include('name="skip_confirmation"')
    end
  end

  # notes-sidebar-improvements T5/S4: DELETE carries skip_confirmation=1
  # only when the dialog checkbox was ticked; the preference is persisted
  # for the current user (the note was just deleted by them), never for
  # anyone else.
  describe 'DELETE /notes/:id — persists the "No volver a preguntar" preference (S4)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan Q3') }

    it 'stores the preference when skip_confirmation=1 was submitted' do
      expect do
        delete note_path(note), params: { skip_confirmation: '1' }
      end.to change(Note, :count).by(-1)

      expect(user.reload.skip_note_delete_confirmation).to be(true)
    end

    it 'leaves the preference untouched when deleting without the checkbox' do
      delete note_path(note)

      expect(user.reload.skip_note_delete_confirmation).to be(false)
    end

    it 'never touches another user\'s preference' do
      other_user = create(:user, :confirmed)

      delete note_path(note), params: { skip_confirmation: '1' }

      expect(other_user.reload.skip_note_delete_confirmation).to be(false)
      expect(user.reload.skip_note_delete_confirmation).to be(true)
    end
  end

  # notes-sidebar-improvements T5/S4: with the preference on, the NOTE row's
  # context menu deletes immediately (button_to DELETE) and offers the
  # re-enable path; other rows (folders) keep the dialog link.
  describe 'sidebar context menu when the preference is on (S4)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan Q3') }

    it 'renders the direct-delete button and the re-enable item for notes' do
      user.update!(skip_note_delete_confirmation: true)
      get note_path(note)

      expect(response.body).to include('Pedir confirmación al eliminar')
      expect(response.body).to match(/action="#{Regexp.escape(note_path(note))}"[\s\S]{0,400}?value="delete"/)
      # The confirm_delete -> dialog two-step is gone from the note row.
      expect(response.body).not_to include(confirm_delete_note_path(note))
    end

    it 'keeps the dialog link in a folder\'s context menu (notes-only opt-in)' do
      user.update!(skip_note_delete_confirmation: true)
      get root_path

      expect(response.body).to include(confirm_delete_folder_path(folder))
    end
  end

  # notes-sidebar-improvements T6/S6: the sidebar renders each folder's
  # notes in the CURRENT user's saved `notes_sort` order (in memory on the
  # preloaded notes — Bullet raises on a per-folder N+1). Fixed
  # timestamps/positions make every value's order distinct (see
  # spec/helpers/sidebar_helper_spec.rb for the same fixture rationale).
  describe 'GET / — notes render in the saved sort order (T6/S6)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:notes) do
      [
        create(:note, folder: folder, title: 'Zarza').tap do |n|
          n.assign_attributes(created_at: 3.days.ago, updated_at: 5.days.ago, position: 5)
          n.save!(validate: false)
        end,
        create(:note, folder: folder, title: 'Ángel').tap do |n|
          n.assign_attributes(created_at: 1.day.ago, updated_at: 6.days.ago, position: 0)
          n.save!(validate: false)
        end,
        create(:note, folder: folder, title: 'café').tap do |n|
          n.assign_attributes(created_at: 2.days.ago, updated_at: 4.days.ago, position: 9)
          n.save!(validate: false)
        end
      ]
    end

    expected_orders = {
      'created_asc' => %w[Ángel Zarza café],
      'created_desc' => %w[Ángel café Zarza],
      'name_asc' => %w[Ángel café Zarza],
      'name_desc' => %w[Zarza café Ángel],
      'updated_desc' => %w[café Zarza Ángel]
    }.freeze

    it 'renders each of the five saved orders inside the folder' do
      expected_orders.each do |value, titles|
        patch preference_path, params: { preference: { notes_sort: value } }
        get root_path

        rendered = titles.map { |t| response.body.index(t) }
        expect(rendered).to eq(rendered.sort), "with #{value}: expected #{titles}"
      end
    end

    it 'does not N+1 query notes across folders when sorting (Bullet raises)' do
      other_folder = create(:folder, user: user, name: 'Personal')
      create(:note, folder: other_folder, title: 'Otra')

      patch preference_path, params: { preference: { notes_sort: 'name_desc' } }

      expect { get root_path }.not_to raise_error
    end

    it 'leaves other users\' notes and preferences untouched' do
      other_user = create(:user, :confirmed)
      other_folder = create(:folder, user: other_user, name: 'Ajena')
      create(:note, folder: other_folder, title: 'Secreto')

      patch preference_path, params: { preference: { notes_sort: 'name_asc' } }
      get root_path

      expect(response.body).not_to include('Secreto')
      expect(other_user.reload.notes_sort).to eq('created_asc')
      expect(other_folder.notes.order(:id).map(&:title)).to eq(['Secreto'])
    end
  end

  # odd/tasks/data-loss-audit.md A1: the editor tells a page rendered before
  # its own save from one rendered after somebody else's by this version.
  describe 'the note version sent to the editor' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }

    def version
      (note.reload.updated_at.to_r * 1_000_000).to_i
    end

    it 'renders it on the note page' do
      get note_path(note)

      expect(response.body).to include(%(data-editor-version-value="#{version}"))
    end

    it 'answers a body save with the new version' do
      before_save = version

      patch note_path(note), params: { note: { body: { type: 'doc', content: [{ type: 'paragraph' }] } },
                                       base_version: 1 }, as: :json

      expect(response).to have_http_status(:no_content)
      expect(response.headers['X-Note-Version']).to eq(version.to_s)
      expect(version).to be > before_save
    end

    it 'sends none with a rejected document' do
      patch note_path(note), params: { note: { body: { type: 'nope' } }, base_version: 1 }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.headers['X-Note-Version']).to be_nil
    end
  end
end
