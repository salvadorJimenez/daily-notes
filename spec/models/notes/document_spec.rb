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
      expect(described_class.new(doc({ 'type' => 'codeBlock', 'content' => [] }))).not_to be_valid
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
