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
  # arrive in T3/T4) and later slices extend it, so it stays a single
  # obvious constant pair. Structure-only rules: anything not explicitly
  # allowed here is rejected — unknown node types, unknown mark types,
  # unknown/extra attribute keys, non-String `text`, oversized payloads
  # and runaway nesting.
  class Document
    include ActiveModel::Validations

    ALLOWED_NODE_TYPES = %w[doc paragraph text heading hardBreak].freeze
    ALLOWED_MARK_TYPES = %w[bold italic strike].freeze

    # `heading` is the only node that carries attrs, and only
    # `{"level": 1..3}` (S3: headings H1-H3, no free font sizes).
    MAX_SERIALIZED_BYTES = 1.megabyte
    MAX_DEPTH = 20

    # Only these top-level keys exist per node type — any extra key is an
    # unknown attribute and is rejected.
    ALLOWED_NODE_KEYS = {
      'doc' => %w[type content],
      'paragraph' => %w[type content],
      'text' => %w[type text marks],
      'heading' => %w[type attrs content],
      'hardBreak' => %w[type]
    }.freeze

    attr_reader :document

    TOO_LARGE_MESSAGE = 'is too large (1 MB maximum)'
    NOT_A_DOC_MESSAGE = 'must be a valid Tiptap document ({"type":"doc"})'
    INVALID_NODE_MESSAGE = 'contains a node, mark or attribute that is not allowed'

    def initialize(document)
      @document = document
    end

    private

    validate :serialized_size_within_cap
    validate :document_is_a_doc, unless: :too_large?
    validate :tree_is_allowed, unless: :root_invalid?

    def too_large?
      document.to_json.bytesize > MAX_SERIALIZED_BYTES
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

      return false unless node.fetch('content', []).is_a?(Array)

      node.fetch('content', []).all? { |child| valid_tree?(child, depth + 1) }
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
