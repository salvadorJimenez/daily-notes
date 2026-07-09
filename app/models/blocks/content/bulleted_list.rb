# frozen_string_literal: true

module Blocks
  module Content
    # Shape: { "items" => ["...", "..."] }
    class BulletedList < Base
      def self.blank_content
        { 'items' => [] }
      end

      def self.from_params(content_params, _existing_content = {})
        { 'items' => ordered_array(content_params['items']).map(&:to_s) }
      end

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
