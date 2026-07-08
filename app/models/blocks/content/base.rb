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
