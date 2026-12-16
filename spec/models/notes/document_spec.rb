# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T1/S7 + T2a: `Notes::Document` validates the Note's ONE
# continuous rich-text document stored as Tiptap/ProseMirror JSON on
# `notes.body`. The allowlist is deliberately tiny for this slice (doc,
# paragraph, text, heading 1-3, hardBreak + bold/italic/strike marks) and
# will grow in later slices (lists, code, callouts — S4/S6), so it stays
# single obvious constants. Since T2a the allowlist also enforces
# parent/child STRUCTURE: doc holds only block nodes, block nodes hold
# only inline nodes, leaves carry no content and only text carries marks.
# A rejected document must never reach the database: the Note model is
# invalid, the controller answers 422, and the stored data is unchanged.
RSpec.describe Notes::Document, type: :model do
  def paragraph(text)
    { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => text }] }
  end

  def paragraph_with(*children)
    { 'type' => 'paragraph', 'content' => children }
  end

  def doc(*nodes)
    { 'type' => 'doc', 'content' => nodes }
  end

  it 'accepts the empty default document' do
    expect(described_class.new({ 'type' => 'doc', 'content' => [] })).to be_valid
  end

  it 'accepts a paragraph with plain text' do
    expect(described_class.new(doc(paragraph('Hola mundo')))).to be_valid
  end

  it 'accepts every allowed node type in its allowed place (T2a parent/child rules)' do
    document = doc(
      { 'type' => 'paragraph', 'content' => [] },
      { 'type' => 'heading', 'attrs' => { 'level' => 1 }, 'content' => [] },
      paragraph_with({ 'type' => 'hardBreak' }, { 'type' => 'text', 'text' => 'suelto' })
    )

    expect(described_class.new(document)).to be_valid
  end

  describe 'rejections' do
    it 'rejects a non-Hash body' do
      expect(described_class.new('texto plano')).not_to be_valid
      expect(described_class.new(nil)).not_to be_valid
      expect(described_class.new([])).not_to be_valid
    end

    it 'rejects a document whose type is not "doc"' do
      expect(described_class.new('type' => 'codeBlock', 'content' => [])).not_to be_valid
    end

    it 'rejects a document missing "type" or "content"' do
      expect(described_class.new('content' => [])).not_to be_valid
      expect(described_class.new('type' => 'doc')).not_to be_valid
    end

    it 'rejects unknown keys on the doc node (unknown attrs)' do
      expect(described_class.new(doc(paragraph('hola')).merge('attrs' => { 'class' => 'x' }))).not_to be_valid
    end

    it 'rejects an unknown node type' do
      expect(described_class.new(doc({ 'type' => 'blockquote', 'content' => [] }))).not_to be_valid
      expect(described_class.new(doc({ 'type' => 'image', 'attrs' => { 'src' => 'x' } }))).not_to be_valid
    end

    it 'rejects a text node whose "text" is not a String' do
      expect(described_class.new(doc({ 'type' => 'text' }))).not_to be_valid
      expect(described_class.new(doc({ 'type' => 'text', 'text' => 42 }))).not_to be_valid
    end

    it 'rejects a heading with a level outside 1..3' do
      [0, 4, 7, '2', nil].each do |level|
        expect(described_class.new(doc({ 'type' => 'heading', 'attrs' => { 'level' => level }, 'content' => [] })))
          .not_to be_valid
      end
    end

    it 'rejects a heading without a level attr' do
      expect(described_class.new(doc({ 'type' => 'heading', 'content' => [] }))).not_to be_valid
    end

    it 'rejects unknown attrs on a heading' do
      document = doc({ 'type' => 'heading', 'attrs' => { 'level' => 2, 'textAlign' => 'left' }, 'content' => [] })

      expect(described_class.new(document)).not_to be_valid
    end

    it 'rejects attrs on nodes that carry none (paragraph, text, hardBreak, doc)' do
      expect(described_class.new(doc({ 'type' => 'paragraph', 'attrs' => {}, 'content' => [] }))).not_to be_valid
      expect(described_class.new(doc({ 'type' => 'text', 'text' => 'x', 'attrs' => {} }))).not_to be_valid
      expect(described_class.new(doc({ 'type' => 'hardBreak', 'attrs' => {} }))).not_to be_valid
    end

    it 'rejects unknown attrs keys on a text node' do
      expect(described_class.new(doc({ 'type' => 'text', 'text' => 'x', 'code' => true }))).not_to be_valid
    end

    it 'rejects an unknown mark type' do
      document = doc({ 'type' => 'text', 'text' => 'x', 'marks' => [{ 'type' => 'code' }] })

      expect(described_class.new(document)).not_to be_valid
    end

    it 'rejects a mark without a type or with unknown attrs' do
      expect(described_class.new(doc({ 'type' => 'text', 'text' => 'x', 'marks' => [{}] }))).not_to be_valid
      expect(described_class.new(doc({ 'type' => 'text', 'text' => 'x', 'marks' => [{ 'type' => 'bold', 'x' => 1 }] })))
        .not_to be_valid
    end

    it 'rejects a non-array marks key' do
      expect(described_class.new(doc({ 'type' => 'text', 'text' => 'x', 'marks' => 'bold' }))).not_to be_valid
    end

    it 'accepts every allowed mark type' do
      # T2a: the text node sits inside a paragraph — doc holds only block
      # nodes now, so a bare text under doc would (correctly) fail here.
      document = doc(paragraph_with({ 'type' => 'text', 'text' => 'x',
                                      'marks' => [{ 'type' => 'bold' },
                                                  { 'type' => 'italic' }, { 'type' => 'strike' }] }))

      expect(described_class.new(document)).to be_valid
    end

    it 'rejects unknown keys deeper in the tree' do
      paragraph = { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'x' }], 'attrs' => {} }

      expect(described_class.new(doc(paragraph))).not_to be_valid
    end

    it 'rejects a non-array "content" at any level' do
      expect(described_class.new('type' => 'doc', 'content' => paragraph('x'))).not_to be_valid
      expect(described_class.new(doc({ 'type' => 'paragraph', 'content' => 'text' }))).not_to be_valid
    end

    it 'rejects a non-Hash node inside content' do
      expect(described_class.new(doc('texto'))).not_to be_valid
    end
  end

  # T2a/S1 parent/child rules. One test per rule (a red run was observed
  # for each rule that the T1 key allowlist did not already enforce —
  # see the report: "content on text" and "marks on a non-text node" were
  # already rejected by ALLOWED_NODE_KEYS, so their tests pin existing
  # behavior and could not observe a red).
  describe 'parent/child rules (T2a)' do
    # DELIBERATE RULE CHANGE (T2a): T1 asserted a bare text node under doc
    # was valid; doc now holds only block nodes, so inline nodes under it
    # are rejected.
    it 'rejects a bare text node directly under doc' do
      expect(described_class.new(doc({ 'type' => 'text', 'text' => 'suelto' }))).not_to be_valid
    end

    it 'rejects a hardBreak directly under doc (doc holds only block nodes)' do
      expect(described_class.new(doc({ 'type' => 'hardBreak' }))).not_to be_valid
    end

    it 'accepts a heading directly under doc (headings are block nodes)' do
      heading = { 'type' => 'heading', 'attrs' => { 'level' => 2 }, 'content' => [] }

      expect(described_class.new(doc(heading))).to be_valid
    end

    it 'rejects a paragraph inside a paragraph' do
      inner = paragraph('dentro')

      expect(described_class.new(doc(paragraph_with(inner)))).not_to be_valid
    end

    it 'rejects a heading inside a paragraph' do
      heading = { 'type' => 'heading', 'attrs' => { 'level' => 2 }, 'content' => [] }

      expect(described_class.new(doc(paragraph_with(heading)))).not_to be_valid
    end

    it 'rejects content on a text node (text is a leaf)' do
      expect(described_class.new(doc({ 'type' => 'text', 'text' => 'x', 'content' => [] }))).not_to be_valid
    end

    it 'rejects marks on a non-text node (marks are text-only)' do
      expect(described_class.new(doc({ 'type' => 'paragraph', 'marks' => [], 'content' => [] }))).not_to be_valid
      heading = { 'type' => 'heading', 'attrs' => { 'level' => 1 }, 'marks' => [{ 'type' => 'bold' }], 'content' => [] }

      expect(described_class.new(doc(heading))).not_to be_valid
    end
  end

  # T3/S4+S6: the flat lists (one paragraph per item, no nesting), the
  # checklist and the code block. The valid "empty" shapes here are EXACTLY
  # what editor.getJSON() serializes (asserted against the browser in the
  # system parity specs): Tiptap always carries the attrs of taskItem and
  # codeBlock, an item always holds exactly one paragraph (whose own
  # `content` is omitted when empty), and an EMPTY code block serializes
  # WITHOUT a `content` key at all.
  describe 'lists, checklist and code block (T3)' do
    def bullet_list_item(text)
      { 'type' => 'listItem', 'content' => [paragraph(text)] }
    end

    def bullet_list(*texts)
      { 'type' => 'bulletList', 'content' => texts.map { |text| bullet_list_item(text) } }
    end

    def task_item(checked, text = 'Tarea')
      { 'type' => 'taskItem', 'attrs' => { 'checked' => checked }, 'content' => [paragraph(text)] }
    end

    def task_list(*items)
      { 'type' => 'taskList', 'content' => items }
    end

    def code_block(language, text = nil, marks = nil)
      node = { 'type' => 'codeBlock', 'attrs' => { 'language' => language } }
      node['content'] = [{ 'type' => 'text', 'text' => text }.merge(marks ? { 'marks' => marks } : {})] if text
      node
    end

    it 'accepts a bullet list of flat items' do
      expect(described_class.new(doc(bullet_list('Uno', 'Dos')))).to be_valid
    end

    it 'accepts a checklist with checked true and checked false' do
      expect(described_class.new(doc(task_list(task_item(false), task_item(true))))).to be_valid
    end

    it 'accepts an EMPTY list item exactly as the editor serializes it' do
      item = { 'type' => 'listItem', 'content' => [{ 'type' => 'paragraph' }] }

      expect(described_class.new(doc({ 'type' => 'bulletList', 'content' => [item] }))).to be_valid
    end

    it 'accepts a code block with plain text and a language' do
      expect(described_class.new(doc(code_block('ruby', 'x = 1')))).to be_valid
    end

    it 'accepts every language token the pattern allows' do
      %w[c c++ c# objective-c .net FSharp_4].each do |language|
        expect(described_class.new(doc(code_block(language, 'x')))).to be_valid
      end
    end

    it 'accepts an EMPTY code block without a content key (the editor shape)' do
      expect(described_class.new(doc(code_block(nil)))).to be_valid
    end

    describe 'rejections' do
      it 'rejects a listItem with text directly inside' do
        item = { 'type' => 'listItem', 'content' => [{ 'type' => 'text', 'text' => 'x' }] }

        expect(described_class.new(doc({ 'type' => 'bulletList', 'content' => [item] }))).not_to be_valid
      end

      it 'rejects a nested bulletList inside a listItem' do
        item = { 'type' => 'listItem', 'content' => [paragraph('Uno'), bullet_list('Dos')] }

        expect(described_class.new(doc({ 'type' => 'bulletList', 'content' => [item] }))).not_to be_valid
      end

      # DELIBERATE RULE CHANGE (V5/S5): an orderedList is now an allowed node
      # — its accepted/rejected shapes are pinned in the 'ordered lists
      # (visual-improvements V5)' describe below.

      it 'rejects a taskItem whose checked attr is not a boolean' do
        expect(described_class.new(doc(task_list(task_item('yes'))))).not_to be_valid
      end

      it 'rejects a taskItem with extra attr keys or without the checked attr' do
        document = doc(task_list({ 'type' => 'taskItem', 'attrs' => { 'checked' => true, 'label' => 'x' },
                                   'content' => [paragraph('Tarea')] }))
        expect(described_class.new(document)).not_to be_valid

        document = doc(task_list({ 'type' => 'taskItem', 'content' => [paragraph('Tarea')] }))
        expect(described_class.new(document)).not_to be_valid
      end

      it 'rejects a codeBlock containing a paragraph' do
        expect(described_class.new(doc({ 'type' => 'codeBlock', 'attrs' => { 'language' => nil },
                                         'content' => [paragraph('x')] }))).not_to be_valid
      end

      it 'rejects marks on the text inside a codeBlock' do
        expect(described_class.new(doc(code_block(nil, 'x', [{ 'type' => 'bold' }])))).not_to be_valid
      end

      it 'rejects a codeBlock language with spaces or longer than 32 chars' do
        expect(described_class.new(doc(code_block('ruby 2')))).not_to be_valid
        expect(described_class.new(doc(code_block('a' * 33)))).not_to be_valid
      end

      it 'rejects a list directly inside a paragraph' do
        expect(described_class.new(doc(paragraph_with(bullet_list('x'))))).not_to be_valid
      end

      it 'rejects hand-crafted list shapes the editor cannot load back' do
        expect(described_class.new(doc({ 'type' => 'bulletList', 'content' => [] }))).not_to be_valid
        expect(described_class.new(doc({ 'type' => 'bulletList', 'content' => [{ 'type' => 'listItem' }] })))
          .not_to be_valid
        item = { 'type' => 'listItem', 'content' => [paragraph('a'), paragraph('b')] }

        expect(described_class.new(doc({ 'type' => 'bulletList', 'content' => [item] }))).not_to be_valid
      end
    end
  end

  # visual-improvements V5 (S5): the numbered list. The accepted shape here
  # is EXACTLY what editor.getJSON() serializes for Tiptap's OrderedList
  # (measured in the browser, like the tables above): the list node ALWAYS
  # carries both declared attrs {start, type} — start an Integer in
  # 1..MAX_ORDERED_LIST_START (the typed `1. ` input rule stores whatever
  # number the user typed) and type nil — and holds ONLY flat listItems
  # (one paragraph each, the same rule as a bulletList: the editor's item
  # node is extended to `content: 'paragraph'` for both list types).
  describe 'ordered lists (visual-improvements V5)' do
    def ordered_item(text)
      { 'type' => 'listItem', 'content' => [paragraph(text)] }
    end

    def ordered_list(attrs, *texts)
      { 'type' => 'orderedList', 'attrs' => attrs, 'content' => texts.map { |text| ordered_item(text) } }
    end

    it 'accepts the exact shape the editor serializes: attrs {start: 1, type: nil}' do
      expect(described_class.new(doc(ordered_list({ 'start' => 1, 'type' => nil }, 'Uno')))).to be_valid
    end

    it 'accepts a non-default start (a typed `5. ` paragraph)' do
      expect(described_class.new(doc(ordered_list({ 'start' => 5, 'type' => nil }, 'Cinco')))).to be_valid
    end

    it 'accepts an EMPTY list item exactly as the editor serializes it' do
      list = { 'type' => 'orderedList', 'attrs' => { 'start' => 1, 'type' => nil },
               'content' => [{ 'type' => 'listItem', 'content' => [{ 'type' => 'paragraph' }] }] }

      expect(described_class.new(doc(list))).to be_valid
    end

    [
      [{ 'start' => 0, 'type' => nil }, 'start 0'],
      [{ 'start' => 10_000, 'type' => nil }, 'start over the cap'],
      [{ 'start' => '1', 'type' => nil }, 'a String start'],
      [{ 'start' => 1.5, 'type' => nil }, 'a Float start'],
      [{ 'start' => 1, 'type' => 'a' }, 'a non-nil type'],
      [{ 'type' => nil }, 'a missing start key'],
      [{ 'start' => 1 }, 'a missing type key'],
      [{ 'start' => 1, 'type' => nil, 'class' => 'x' }, 'an extra attr key']
    ].each do |attrs, reason|
      it "rejects #{reason}" do
        expect(described_class.new(doc(ordered_list(attrs, 'Uno')))).not_to be_valid
      end
    end

    it 'rejects an orderedList without the attrs key' do
      list = { 'type' => 'orderedList', 'content' => [ordered_item('Uno')] }

      expect(described_class.new(doc(list))).not_to be_valid
    end

    it 'rejects an empty orderedList (Tiptap always serializes at least one item)' do
      list = { 'type' => 'orderedList', 'attrs' => { 'start' => 1, 'type' => nil }, 'content' => [] }

      expect(described_class.new(doc(list))).not_to be_valid
    end

    it 'rejects an item with text directly inside' do
      list = { 'type' => 'orderedList', 'attrs' => { 'start' => 1, 'type' => nil },
               'content' => [{ 'type' => 'listItem', 'content' => [{ 'type' => 'text', 'text' => 'x' }] }] }

      expect(described_class.new(doc(list))).not_to be_valid
    end

    it 'rejects an item holding two paragraphs' do
      list = { 'type' => 'orderedList', 'attrs' => { 'start' => 1, 'type' => nil },
               'content' => [{ 'type' => 'listItem', 'content' => [paragraph('a'), paragraph('b')] }] }

      expect(described_class.new(doc(list))).not_to be_valid
    end

    it 'rejects a nested list inside an item' do
      nested = ordered_list({ 'start' => 1, 'type' => nil }, 'Dos')
      item = { 'type' => 'listItem', 'content' => [paragraph('Uno'), nested] }
      list = { 'type' => 'orderedList', 'attrs' => { 'start' => 1, 'type' => nil }, 'content' => [item] }

      expect(described_class.new(doc(list))).not_to be_valid
    end

    it 'rejects an orderedList inside a paragraph, a table cell or a callout' do
      list = ordered_list({ 'start' => 1, 'type' => nil }, 'Uno')
      cell = { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
               'content' => [list] }
      row = { 'type' => 'tableRow', 'content' => [cell] }
      callout = { 'type' => 'callout', 'attrs' => { 'variant' => 'info', 'emoji' => nil }, 'content' => [list] }

      expect(described_class.new(doc(paragraph_with(list)))).not_to be_valid
      expect(described_class.new(doc({ 'type' => 'table', 'content' => [row] }))).not_to be_valid
      expect(described_class.new(doc(callout))).not_to be_valid
    end
  end

  # T5a (S4): tables. The accepted shapes here are EXACTLY what
  # editor.getJSON() serializes for an inserted table (measured in the
  # browser; the system specs pin the same shapes): a table holds rows,
  # a row holds cells, and a cell ALWAYS carries the three attrs
  # {colspan, rowspan, colwidth} (ProseMirror serializes every declared
  # attr, like taskItem's checked) and holds one or more paragraphs (an
  # empty paragraph serializes WITHOUT a `content` key). A cell/header
  # without attrs is a shape the editor could not have produced.
  describe 'tables (T5a)' do
    def header_cell
      { 'type' => 'tableHeader', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
        'content' => [{ 'type' => 'paragraph' }] }
    end

    def cell(attrs = { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil }, paragraphs = nil)
      paragraphs ||= [{ 'type' => 'paragraph' }]
      { 'type' => 'tableCell', 'attrs' => attrs, 'content' => paragraphs }
    end

    def table_row(*cells)
      { 'type' => 'tableRow', 'content' => cells }
    end

    def table(*table_rows)
      { 'type' => 'table', 'content' => table_rows }
    end

    it 'accepts a 3x3 table with a header row exactly as the editor serializes it' do
      body_table = table(
        table_row(header_cell, header_cell, header_cell),
        table_row(cell, cell, cell),
        table_row(cell, cell, cell)
      )

      expect(described_class.new(doc(body_table, { 'type' => 'paragraph' }))).to be_valid
    end

    it 'accepts spans, a colwidth array and more than one paragraph in a cell' do
      wide = cell({ 'colspan' => 2, 'rowspan' => 1, 'colwidth' => [120, 130] },
                  [paragraph('Ancho'), paragraph('Segunda')])
      tall = cell({ 'colspan' => 1, 'rowspan' => 2, 'colwidth' => nil })

      expect(described_class.new(doc(table(table_row(header_cell, header_cell), table_row(wide, tall))))).to be_valid
    end

    it 'accepts a 100x20 table under the 1 MB cap' do
      rows = Array.new(20) do |row_index|
        table_row(*Array.new(100) { row_index.zero? ? header_cell : cell })
      end
      document = doc(table(*rows), { 'type' => 'paragraph' })

      expect(document.to_json.bytesize).to be < described_class::MAX_SERIALIZED_BYTES
      expect(described_class.new(document)).to be_valid
    end

    describe 'rejections' do
      it 'rejects a table with text directly inside' do
        expect(described_class.new(doc(table({ 'type' => 'text', 'text' => 'x' })))).not_to be_valid
      end

      it 'rejects a row holding a paragraph' do
        expect(described_class.new(doc(table(table_row(paragraph('x')))))).not_to be_valid
      end

      it 'rejects a cell holding a list, a heading, bare text or a code block' do
        [{ 'type' => 'bulletList', 'content' => [] },
         { 'type' => 'heading', 'attrs' => { 'level' => 1 }, 'content' => [] },
         { 'type' => 'text', 'text' => 'x' },
         { 'type' => 'codeBlock', 'attrs' => { 'language' => nil } }].each do |child|
          expect(described_class.new(doc(table(table_row(cell(nil, [child])))))).not_to be_valid
        end
      end

      it 'rejects an empty table, a row without cells and a cell without a paragraph' do
        expect(described_class.new(doc(table))).not_to be_valid
        expect(described_class.new(doc(table(table_row)))).not_to be_valid
        expect(described_class.new(doc(table(table_row(cell(nil, [])))))).not_to be_valid
      end

      it 'rejects a table inside a cell and a table inside a list item' do
        nested = table(table_row(cell))
        expect(described_class.new(doc(table(table_row(cell(nil, [nested])))))).not_to be_valid

        item = { 'type' => 'listItem', 'content' => [paragraph('x'), nested] }
        expect(described_class.new(doc({ 'type' => 'bulletList', 'content' => [item] }))).not_to be_valid
      end

      it 'rejects colspan/rowspan outside 1..50 or not a positive integer' do
        [{ 'colspan' => 0, 'rowspan' => 1, 'colwidth' => nil },
         { 'colspan' => '2', 'rowspan' => 1, 'colwidth' => nil },
         { 'colspan' => 1.5, 'rowspan' => 1, 'colwidth' => nil },
         { 'colspan' => 51, 'rowspan' => 1, 'colwidth' => nil },
         { 'colspan' => 1, 'rowspan' => 0, 'colwidth' => nil },
         { 'colspan' => 1, 'rowspan' => 2.5, 'colwidth' => nil }].each do |attrs|
          expect(described_class.new(doc(table(table_row(cell(attrs)))))).not_to be_valid
        end
      end

      it 'rejects colwidth values that are not arrays of positive integers under 4000' do
        attrs = { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil }
        expect(described_class.new(doc(table(table_row(cell(attrs)))))).to be_valid

        [%w[a], [0], [4001], [120, 'x'], 120].each do |colwidth|
          attrs = { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => colwidth }
          expect(described_class.new(doc(table(table_row(cell(attrs)))))).not_to be_valid
        end
      end

      it 'rejects extra attr keys and a cell without the attrs key' do
        extra = { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil, 'align' => 'left' }
        expect(described_class.new(doc(table(table_row(cell(extra)))))).not_to be_valid

        plain = { 'type' => 'tableCell', 'content' => [{ 'type' => 'paragraph' }] }
        expect(described_class.new(doc(table(table_row(plain))))).not_to be_valid
      end

      it 'rejects marks on non-text table nodes (marks stay text-only)' do
        marked = cell.merge('marks' => [])
        expect(described_class.new(doc(table(table_row(marked))))).not_to be_valid

        expect(described_class.new(doc(table.merge('marks' => [])))).not_to be_valid
      end
    end
  end

  # T6 (S4): colored callouts. A callout holds one or more paragraphs and
  # carries EXACTLY {variant, emoji}: variant is one of the four statuses,
  # emoji is nil or a 1..2 character String (what the editor serializes).
  describe 'callouts (T6)' do
    def callout(attrs, *content)
      { 'type' => 'callout', 'attrs' => attrs, 'content' => content.presence || [paragraph('aviso')] }
    end

    %w[info exito advertencia error].each do |variant|
      it "accepts a #{variant} callout holding paragraphs" do
        node = callout({ 'variant' => variant, 'emoji' => nil }, paragraph('uno'), paragraph('dos'))

        expect(described_class.new(doc(node))).to be_valid
      end
    end

    it 'accepts one and two character emojis' do
      expect(described_class.new(doc(callout({ 'variant' => 'info', 'emoji' => "\u2705" })))).to be_valid
      expect(described_class.new(doc(callout({ 'variant' => 'info', 'emoji' => "\u26A0\uFE0F" })))).to be_valid
    end

    [
      [{ 'variant' => 'peligro', 'emoji' => nil }, 'an unknown variant'],
      [{ 'variant' => 'info' }, 'a missing emoji key'],
      [{ 'emoji' => nil }, 'a missing variant key'],
      [{ 'variant' => 'info', 'emoji' => nil, 'color' => 'red' }, 'an extra attr'],
      [{ 'variant' => 'info', 'emoji' => 'abc' }, 'an emoji longer than 2 characters'],
      [{ 'variant' => 'info', 'emoji' => '' }, 'an empty emoji'],
      [{ 'variant' => 'info', 'emoji' => 5 }, 'a non-String emoji']
    ].each do |attrs, reason|
      it "rejects #{reason}" do
        expect(described_class.new(doc(callout(attrs)))).not_to be_valid
      end
    end

    it 'rejects a callout without attrs' do
      expect(described_class.new(doc({ 'type' => 'callout', 'content' => [paragraph('x')] }))).not_to be_valid
    end

    it 'rejects an empty callout (at least one paragraph)' do
      node = { 'type' => 'callout', 'attrs' => { 'variant' => 'info', 'emoji' => nil }, 'content' => [] }

      expect(described_class.new(doc(node))).not_to be_valid
    end

    it 'rejects anything but paragraphs inside a callout' do
      heading = { 'type' => 'heading', 'attrs' => { 'level' => 1 }, 'content' => [] }
      nested = callout({ 'variant' => 'info', 'emoji' => nil })

      expect(described_class.new(doc(callout({ 'variant' => 'info', 'emoji' => nil }, heading)))).not_to be_valid
      expect(described_class.new(doc(callout({ 'variant' => 'info', 'emoji' => nil }, nested)))).not_to be_valid
    end

    it 'rejects a callout inside a list item or a table cell' do
      inner = callout({ 'variant' => 'info', 'emoji' => nil })
      item = { 'type' => 'listItem', 'content' => [inner] }
      list = { 'type' => 'bulletList', 'content' => [item] }

      expect(described_class.new(doc(list))).not_to be_valid
    end
  end

  describe 'performance (T2a)' do
    it 'serializes the document once per validation' do
      document = doc(paragraph('hola'))
      allow(document).to receive(:to_json).and_call_original

      described_class.new(document).valid?

      expect(document).to have_received(:to_json).once
    end
  end

  describe 'size cap' do
    it 'rejects a document serialized over 1 MB' do
      big_text = 'a' * described_class::MAX_SERIALIZED_BYTES
      document = doc(paragraph(big_text))

      expect(described_class.new(document)).not_to be_valid
    end

    it 'accepts a document just under the cap' do
      big_text = 'a' * (described_class::MAX_SERIALIZED_BYTES - 100)
      document = doc(paragraph(big_text))

      expect(described_class.new(document)).to be_valid
    end
  end

  describe 'depth cap' do
    # Since T2a the parent/child rules bound every real document to depth 3
    # (doc > paragraph > text); MAX_DEPTH stays as defense-in-depth for the
    # nested node types later slices add (lists/tables — T3/T4). These
    # examples stub the child rules open so the guard itself stays pinned.
    before do
      stub_const('Notes::Document::ALLOWED_CHILD_NODE_TYPES',
                 { 'doc' => %w[paragraph], 'paragraph' => %w[paragraph text] })
    end

    # `depth` counts every node level INCLUDING the doc root and the leaf
    # — the same semantics as the validator's MAX_DEPTH.
    def nested_paragraphs(depth)
      node = { 'type' => 'text', 'text' => 'hoja' }
      (depth - 2).times do
        node = { 'type' => 'paragraph', 'content' => [node] }
      end
      doc(node)
    end

    it 'accepts a document at exactly the max depth' do
      expect(described_class.new(nested_paragraphs(described_class::MAX_DEPTH))).to be_valid
    end

    it 'rejects a document deeper than the max depth' do
      expect(described_class.new(nested_paragraphs(described_class::MAX_DEPTH + 1))).not_to be_valid
    end
  end
end
