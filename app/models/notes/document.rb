# frozen_string_literal: true

module Notes
  # Validates the JSONB `body` of a Note: the note's ONE continuous
  # rich-text document, stored as Tiptap/ProseMirror JSON
  # (continuous-editor T1/S7). A rejected document must never reach the
  # database — the model is invalid, the controller answers 422, and the
  # stored data is unchanged.
  #
  # The allowlist is deliberately tiny for the first slice (S3 narrowed
  # the engine to headings H1-H3 + normal text) and later slices extend
  # it, so it stays a set of single obvious constants. Structure rules
  # (T2a/S1, extended in T3): anything not explicitly allowed here is
  # rejected — unknown node types, unknown mark types, unknown/extra
  # attribute keys, nodes in a place their type does not allow,
  # non-String `text`, oversized payloads and runaway nesting.
  class Document
    include ActiveModel::Validations

    attr_reader :document

    ALLOWED_NODE_TYPES = %w[
      doc paragraph text heading hardBreak bulletList listItem orderedList taskList taskItem codeBlock
      table tableRow tableCell tableHeader callout
    ].freeze
    ALLOWED_MARK_TYPES = %w[bold italic strike].freeze

    MAX_SERIALIZED_BYTES = 1.megabyte
    MAX_DEPTH = 20

    # T2a/S1 parent/child rules as single obvious constants — later slices
    # (tables T5a, callouts T6) extend these and the maps below: `doc`
    # holds only block nodes; inline nodes are leaves; only `text` carries
    # marks — NONE inside a codeBlock (checked in valid_child?).
    BLOCK_NODE_TYPES = %w[paragraph heading bulletList orderedList taskList codeBlock table callout].freeze
    INLINE_NODE_TYPES = %w[text hardBreak].freeze

    # Children each container node may hold. A node type missing here is a
    # leaf: it may not carry content at all. T3 (S4): flat by construction —
    # a bulletList holds only listItems, a taskList only taskItems, and an
    # item holds ONLY one paragraph (the Tiptap item nodes' `content` is
    # configured to the same single paragraph). T5a (S4): a table holds
    # only rows, a row only cells/headers (at least one of each) and a
    # cell/header holds one or more paragraphs ONLY — the Tiptap cell nodes
    # are extended to `content: 'paragraph+'` so lists, headings and code
    # blocks can never be produced inside a cell, and a table inside a
    # cell or a list item is rejected by these rules. T6 (S4): a callout
    # holds one or more paragraphs ONLY (the Tiptap node declares
    # `content: 'paragraph+'`), so it can never nest or hold other blocks.
    # V5 (S5): an orderedList holds only listItems — the SAME flat item node
    # as a bulletList.
    ALLOWED_CHILD_NODE_TYPES = {
      'doc' => BLOCK_NODE_TYPES, 'paragraph' => INLINE_NODE_TYPES, 'heading' => INLINE_NODE_TYPES,
      'bulletList' => %w[listItem], 'listItem' => %w[paragraph], 'orderedList' => %w[listItem],
      'taskList' => %w[taskItem], 'taskItem' => %w[paragraph], 'codeBlock' => %w[text],
      'table' => %w[tableRow], 'tableRow' => %w[tableCell tableHeader],
      'tableCell' => %w[paragraph], 'tableHeader' => %w[paragraph], 'callout' => %w[paragraph]
    }.freeze

    # Tiptap always serializes a list WITH its item(s) and an item WITH its
    # one paragraph, so anything outside [minimum, maximum] is a hand-made
    # shape the editor could not load back — rejected. A codeBlock may be
    # empty (the editor serializes it WITHOUT a `content` key).
    CHILD_COUNT_RULES = {
      'bulletList' => [1, nil], 'listItem' => [1, 1], 'orderedList' => [1, nil],
      'taskList' => [1, nil], 'taskItem' => [1, 1],
      'table' => [1, nil], 'tableRow' => [1, nil], 'tableCell' => [1, nil], 'tableHeader' => [1, nil],
      'callout' => [1, nil]
    }.freeze

    # The attr rule (a NodeAttrs predicate) of every node type that carries
    # attrs besides the table cells (CellAttrs) — a type missing here has no
    # attr rule.
    ATTR_RULES = {
      'heading' => :valid_heading?, 'orderedList' => :valid_ordered_list?, 'taskItem' => :valid_task_item?,
      'codeBlock' => :valid_code_block?, 'callout' => :valid_callout?
    }.freeze

    # Only these top-level keys exist per node type — any extra key is an
    # unknown attribute and is rejected.
    ALLOWED_NODE_KEYS = {
      'doc' => %w[type content], 'paragraph' => %w[type content], 'text' => %w[type text marks],
      'heading' => %w[type attrs content], 'hardBreak' => %w[type],
      'bulletList' => %w[type content], 'listItem' => %w[type content],
      'orderedList' => %w[type attrs content], 'taskList' => %w[type content],
      'taskItem' => %w[type attrs content], 'codeBlock' => %w[type attrs content],
      'table' => %w[type content], 'tableRow' => %w[type content],
      'tableCell' => %w[type attrs content], 'tableHeader' => %w[type attrs content],
      'callout' => %w[type attrs content]
    }.freeze

    TOO_LARGE_MESSAGE = 'is too large (1 MB maximum)'
    NOT_A_DOC_MESSAGE = 'must be a valid Tiptap document ({"type":"doc"})'
    INVALID_NODE_MESSAGE = 'contains a node, mark or attribute that is not allowed'

    def initialize(document)
      @document = document
    end

    validate :serialized_size_within_cap
    validate :document_is_allowed, unless: :too_large?

    private

    # T2a: consulted by two callbacks above, so the document is serialized
    # ONCE per validation and the result is memoized (the document itself
    # is immutable).
    def too_large?
      return @too_large if defined?(@too_large)

      @too_large = document.to_json.bytesize > MAX_SERIALIZED_BYTES
    end

    def serialized_size_within_cap
      errors.add(:base, TOO_LARGE_MESSAGE) if too_large?
    end

    # The whole-document checks in one callback: the root must BE a doc
    # (NOT_A_DOC_MESSAGE), then the whole node tree must be allowed
    # (INVALID_NODE_MESSAGE) — the walk is skipped when the root failed.
    def document_is_allowed
      return errors.add(:base, NOT_A_DOC_MESSAGE) unless root_is_valid?

      errors.add(:base, INVALID_NODE_MESSAGE) unless valid_tree?(document, 1)
    end

    def root_is_valid?
      document.is_a?(Hash) && document['type'] == 'doc' && document['content'].is_a?(Array) &&
        (document.keys - ALLOWED_NODE_KEYS['doc']).empty?
    end

    def valid_tree?(node, depth)
      return false unless valid_node?(node, depth)

      # A child must be a node type the parent's place allows — e.g.
      # text/hardBreak under doc, or a paragraph inside a paragraph, are
      # rejected here. Leaf nodes (no entry in ALLOWED_CHILD_NODE_TYPES)
      # carry no content of their own.
      allowed_children = ALLOWED_CHILD_NODE_TYPES[node['type']]
      allowed_children.nil? || valid_children?(node, allowed_children, depth)
    end

    def valid_children?(node, allowed_children, depth)
      children = node.fetch('content', [])
      return false unless children.is_a?(Array) && child_count_ok?(node['type'], children)

      children.all? { |child| valid_child?(node, child, allowed_children, depth) }
    end

    # T3 (S6): a codeBlock holds ONLY plain text — its text nodes carry no
    # marks (the editor schema forbids marks there too).
    def valid_child?(node, child, allowed_children, depth)
      child.is_a?(Hash) && allowed_children.include?(child['type']) &&
        (node['type'] != 'codeBlock' || child['marks'].blank?) && valid_tree?(child, depth + 1)
    end

    # T3 (S4): Tiptap requires a list to hold items and an item to hold
    # exactly one paragraph, so anything outside [minimum, maximum] is a
    # shape the editor could not have produced (nor load back).
    def child_count_ok?(type, children)
      rule = CHILD_COUNT_RULES[type]
      rule.nil? || children.size.between?(rule.first, rule.last || children.size)
    end

    def valid_node?(node, depth)
      return false unless node.is_a?(Hash)

      type = node['type']
      return false unless ALLOWED_NODE_TYPES.include?(type) &&
                          (node.keys - ALLOWED_NODE_KEYS[type]).empty? && depth <= MAX_DEPTH

      valid_node_shape?(node, type) && valid_marks?(node['marks'])
    end

    def valid_node_shape?(node, type)
      return node['text'].is_a?(String) if type == 'text'
      return CellAttrs.valid?(node['attrs']) if %w[tableCell tableHeader].include?(type)

      rule = ATTR_RULES[type]
      rule.nil? || NodeAttrs.public_send(rule, node['attrs'])
    end

    def valid_marks?(marks)
      marks.nil? || (marks.is_a?(Array) &&
        marks.all? { |mark| mark.is_a?(Hash) && mark.keys == ['type'] && ALLOWED_MARK_TYPES.include?(mark['type']) })
    end
  end
end
