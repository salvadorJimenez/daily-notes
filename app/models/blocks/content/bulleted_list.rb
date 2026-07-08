# frozen_string_literal: true

module Blocks
  module Content
    # Shape: { "items" => ["...", "..."] }
    class BulletedList < Base
      private

      def validate_shape
        items = content['items']

        if !items.is_a?(Array)
          errors.add(:content, 'must include an "items" array')
        elsif items.any? { |item| !item.is_a?(String) }
          errors.add(:content, '"items" entries must all be plain text')
        end
      end
    end
  end
end
