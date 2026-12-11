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
      doc paragraph text heading hardBreak bulletList listItem taskList taskItem codeBlock
    ].freeze
    ALLOWED_MARK_TYPES = %w[bold italic strike].freeze

    MAX_SERIALIZED_BYTES = 1.megabyte
    MAX_DEPTH = 20

    # T3 (S6): the `codeBlock` language token the backtick input rule stores.
    LANGUAGE_PATTERN = /\A[A-Za-z0-9_+#.-]+\z/

    # T2a/S1 parent/child rules as single obvious constants — later slices
    # (tables, callouts in T5/T6) extend these and the maps below: `doc`
    # holds only block nodes; inline nodes are leaves with no content of
    # their own; and only `text` carries marks — NONE inside a codeBlock
    # (checked in valid_tree?, it holds only plain text).
    BLOCK_NODE_TYPES = %w[paragraph heading bulletList taskList codeBlock].freeze
    INLINE_NODE_TYPES = %w[text hardBreak].freeze

    # Children each container node may hold. A node type missing here is a
    # leaf: it may not carry content at all. T3 (S4): flat by construction —
    # a bulletList holds only listItems, a taskList only taskItems, and an
    # item holds ONLY one paragraph (no nesting, no ordered lists; the
    # Tiptap item nodes' `content` is configured to the same single
    # paragraph so the browser can never produce more than this accepts).
    ALLOWED_CHILD_NODE_TYPES = {
      'doc' => BLOCK_NODE_TYPES, 'paragraph' => INLINE_NODE_TYPES, 'heading' => INLINE_NODE_TYPES,
      'bulletList' => %w[listItem], 'listItem' => %w[paragraph],
      'taskList' => %w[taskItem], 'taskItem' => %w[paragraph], 'codeBlock' => %w[text]
    }.freeze

    # Tiptap always serializes a list WITH its item(s) and an item WITH its
    # one paragraph (the schema requires them), so an empty list, an item
    # without its paragraph, or an item with more than one is a hand-crafted
    # shape the editor could not load back — rejected. A codeBlock may be
    # empty: the editor serializes an empty one WITHOUT a `content` key
    # (the system parity specs assert that browser shape).
    CHILD_COUNT_RULES = {
      'bulletList' => [1, nil], 'listItem' => [1, 1], 'taskList' => [1, nil], 'taskItem' => [1, 1]
    }.freeze

    # Only these top-level keys exist per node type — any extra key is an
    # unknown attribute and is rejected.
    ALLOWED_NODE_KEYS = {
      'doc' => %w[type content], 'paragraph' => %w[type content], 'text' => %w[type text marks],
      'heading' => %w[type attrs content], 'hardBreak' => %w[type],
      'bulletList' => %w[type content], 'listItem' => %w[type content], 'taskList' => %w[type content],
      'taskItem' => %w[type attrs content], 'codeBlock' => %w[type attrs content]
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
      case type
      when 'text' then node['text'].is_a?(String)
      when 'heading' then valid_heading_attrs?(node['attrs'])
      when 'taskItem' then valid_task_item_attrs?(node['attrs'])
      when 'codeBlock' then valid_code_block_attrs?(node['attrs'])
      else true
      end
    end

    # `heading` is the only node that carries attrs, and only
    # `{"level": 1..3}` (S3: headings H1-H3, no free font sizes).
    def valid_heading_attrs?(attrs)
      attrs.is_a?(Hash) && attrs.keys.sort == %w[level] &&
        attrs['level'].is_a?(Integer) && (1..3).cover?(attrs['level'])
    end

    # T3 (S4): `taskItem` carries only {"checked" => true|false} — exactly
    # that key, a real boolean. Tiptap always serializes the attr, so a
    # missing one is a hand-crafted shape and is rejected.
    def valid_task_item_attrs?(attrs)
      attrs.is_a?(Hash) && attrs.keys.sort == %w[checked] && [true, false].include?(attrs['checked'])
    end

    # T3 (S6): `codeBlock` carries only {"language" => ...} — nil (the
    # editor's default for ```) or a 1..32 char token such as `ruby`,
    # `c++`, `c#` or `.net`, matching the language word the backtick input
    # rule stores. Tiptap always serializes the attr.
    def valid_code_block_attrs?(attrs)
      return false unless attrs.is_a?(Hash) && attrs.keys.sort == %w[language]

      language = attrs['language']
      language.nil? ||
        (language.is_a?(String) && (1..32).cover?(language.length) && language.match?(LANGUAGE_PATTERN))
    end

    def valid_marks?(marks)
      marks.nil? || (marks.is_a?(Array) &&
        marks.all? { |mark| mark.is_a?(Hash) && mark.keys == ['type'] && ALLOWED_MARK_TYPES.include?(mark['type']) })
    end
  end
end
