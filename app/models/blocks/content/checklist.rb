# frozen_string_literal: true

module Blocks
  module Content
    # Shape: { "items" => [{ "text" => "...", "checked" => true|false }, ...] }
    class Checklist < Base
      private

      def validate_shape
        items = content['items']

        return if items.is_a?(Array) && items.all? { |item| valid_item?(item) }

        errors.add(:content, 'must include an "items" array of {"text", "checked"} entries')
      end

      def valid_item?(item)
        item.is_a?(Hash) && item['text'].is_a?(String) && [true, false].include?(item['checked'])
      end
    end
  end
end
