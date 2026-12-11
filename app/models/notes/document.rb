# frozen_string_literal: true

module Notes
  # Validates the JSONB `body` of a Note: the note's ONE continuous
  # rich-text document, stored as Tiptap/ProseMirror JSON
  # (continuous-editor T1/S7). A rejected document must never reach the
  # database — the model is invalid, the controller answers 422, and the
  # stored data is unchanged.
  #
  # The allowlist is deliberately tiny for this first slice (S3 narrowed
  # the engine to headings H1-H3 + normal text; lists/code/callouts
  # arrive in T3/T4) and later slices extend it, so it stays a set of
  # single obvious constants. Structure rules (T2a/S1): anything not
  # explicitly allowed here is rejected — unknown node types, unknown mark
  # types, unknown/extra attribute keys, nodes in a place their type does
  # not allow, non-String `text`, oversized payloads and runaway nesting.
  class Document
    include ActiveModel::Validations

    attr_reader :document

    ALLOWED_NODE_TYPES = %w[doc paragraph text heading hardBreak].freeze
    ALLOWED_MARK_TYPES = %w[bold italic strike].freeze

    MAX_SERIALIZED_BYTES = 1.megabyte
    MAX_DEPTH = 20

    # T2a/S1 parent/child rules as single obvious constants — later slices
    # (lists, tables, callouts in T3/T4) extend these and the two maps
    # below: `doc` holds only block nodes; block nodes hold only inline
    # nodes; inline nodes are leaves with no content of their own; and
    # only `text` carries marks (its ALLOWED_NODE_KEYS entry is the only
    # one listing `marks`).
    BLOCK_NODE_TYPES = %w[paragraph heading].freeze
    INLINE_NODE_TYPES = %w[text hardBreak].freeze

    # Children each container node may hold. A node type missing here is a
    # leaf: it may not carry content at all.
    ALLOWED_CHILD_NODE_TYPES = {
      'doc' => BLOCK_NODE_TYPES,
      'paragraph' => INLINE_NODE_TYPES,
      'heading' => INLINE_NODE_TYPES
    }.freeze

    # Only these top-level keys exist per node type — any extra key is an
    # unknown attribute and is rejected.
    ALLOWED_NODE_KEYS = {
      'doc' => %w[type content],
      'paragraph' => %w[type content],
      'text' => %w[type text marks],
      'heading' => %w[type attrs content],
      'hardBreak' => %w[type]
    }.freeze

    TOO_LARGE_MESSAGE = 'is too large (1 MB maximum)'
    NOT_A_DOC_MESSAGE = 'must be a valid Tiptap document ({"type":"doc"})'
    INVALID_NODE_MESSAGE = 'contains a node, mark or attribute that is not allowed'

    def initialize(document)
      @document = document
    end

    validate :serialized_size_within_cap
    validate :document_is_a_doc, unless: :too_large?
    validate :tree_is_allowed, unless: :root_invalid?

    private

    # T2a: consulted by two callbacks above, so the document is serialized
    # ONCE per validation and the result is memoized (the document itself
    # is immutable).
    def too_large?
      return @too_large if defined?(@too_large)

      @too_large = document.to_json.bytesize > MAX_SERIALIZED_BYTES
    end

    def root_invalid?
      errors.added?(:base, NOT_A_DOC_MESSAGE)
    end

    def serialized_size_within_cap
      errors.add(:base, TOO_LARGE_MESSAGE) if too_large?
    end

    def document_is_a_doc
      errors.add(:base, NOT_A_DOC_MESSAGE) unless root_is_valid?
    end

    def root_is_valid?
      document.is_a?(Hash) &&
        document['type'] == 'doc' &&
        document['content'].is_a?(Array) &&
        (document.keys - ALLOWED_NODE_KEYS['doc']).empty?
    end

    # Walks the whole node tree depth-first; a single violation anywhere
    # is one error. `valid?` has already failed if a prior check errored.
    def tree_is_allowed
      return if valid_tree?(document, 1)

      errors.add(:base, INVALID_NODE_MESSAGE)
    end

    def valid_tree?(node, depth)
      return false unless valid_node?(node, depth)

      # T2a/S1: a child must be a node type the parent's place allows —
      # e.g. text/hardBreak under doc, or a paragraph/heading inside a
      # paragraph, are rejected here. Leaf nodes (no entry in
      # ALLOWED_CHILD_NODE_TYPES) carry no content of their own.
      allowed_children = ALLOWED_CHILD_NODE_TYPES[node['type']]
      return true if allowed_children.nil?

      children = node.fetch('content', [])
      return false unless children.is_a?(Array)

      children.all? do |child|
        child.is_a?(Hash) &&
          allowed_children.include?(child['type']) &&
          valid_tree?(child, depth + 1)
      end
    end

    def valid_node?(node, depth)
      return false unless node.is_a?(Hash)
      return false if depth > MAX_DEPTH

      type = node['type']
      return false unless ALLOWED_NODE_TYPES.include?(type)
      return false unless (node.keys - ALLOWED_NODE_KEYS[type]).empty?

      valid_node_shape?(node, type) && valid_marks?(node['marks'])
    end

    def valid_node_shape?(node, type)
      case type
      when 'text'
        node['text'].is_a?(String)
      when 'heading'
        valid_heading_attrs?(node['attrs'])
      else
        true
      end
    end

    # `heading` is the only node that carries attrs, and only
    # `{"level": 1..3}` (S3: headings H1-H3, no free font sizes).
    def valid_heading_attrs?(attrs)
      attrs.is_a?(Hash) &&
        attrs.keys.sort == %w[level] &&
        attrs['level'].is_a?(Integer) &&
        (1..3).cover?(attrs['level'])
    end

    def valid_marks?(marks)
      return true if marks.nil?

      marks.is_a?(Array) && marks.all? do |mark|
        mark.is_a?(Hash) && mark.keys == ['type'] && ALLOWED_MARK_TYPES.include?(mark['type'])
      end
    end
  end
end
