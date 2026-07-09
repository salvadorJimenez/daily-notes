# frozen_string_literal: true

module Blocks
  module Content
    # Shared validation scaffolding for per-block-type content shape POROs.
    # Subclasses implement `#validate_shape` and add errors on `:content`.
    class Base
      include ActiveModel::Validations

      attr_reader :content

      def initialize(content)
        @content = content
      end

      # WU4 (block CRUD): form params for array-shaped content (checklist
      # items, bulleted_list items, table rows/cells) arrive as an
      # index-keyed Hash (`{"0" => ..., "1" => ...}`, e.g. from
      # `block[content][items][0][text]`), not a real Array — Rails/Rack
      # parses bracketed-index params into a Hash, not an Array. Subclasses'
      # `.from_params` use this to turn that back into a real, index-ordered
      # Array (or pass an already-real Array through unchanged).
      def self.ordered_array(hash_or_array)
        return hash_or_array if hash_or_array.is_a?(Array)
        return [] unless hash_or_array.is_a?(Hash)

        hash_or_array.sort_by { |index, _| index.to_i }.map { |_, value| value }
      end

      validate :content_is_a_hash
      validate :validate_shape, if: :content_hash?

      private

      def content_is_a_hash
        errors.add(:content, 'must be a Hash') unless content_hash?
      end

      def content_hash?
        content.is_a?(Hash)
      end

      # Subclasses override this to validate their specific shape.
      def validate_shape; end
    end
  end
end
