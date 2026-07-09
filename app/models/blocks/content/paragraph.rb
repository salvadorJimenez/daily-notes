# frozen_string_literal: true

module Blocks
  module Content
    # Shape: { "text" => "..." }
    class Paragraph < Base
      def self.blank_content
        { 'text' => '' }
      end

      def self.from_params(content_params, _existing_content = {})
        { 'text' => content_params['text'].to_s }
      end

      private

      def validate_shape
        errors.add(:content, 'must include a "text" string') unless content['text'].is_a?(String)
      end
    end
  end
end
