# frozen_string_literal: true

module Blocks
  module Content
    # Shape: { "text" => "..." }
    class Paragraph < Base
      private

      def validate_shape
        errors.add(:content, 'must include a "text" string') unless content['text'].is_a?(String)
      end
    end
  end
end
