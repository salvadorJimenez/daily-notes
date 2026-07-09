# frozen_string_literal: true

module Blocks
  module Content
    # Shape: { "items" => [{ "text" => "...", "checked" => true|false }, ...] }
    class Checklist < Base
      def self.blank_content
        { 'items' => [] }
      end

      # Checkboxes only submit their param when checked (see
      # `check_box_tag` in the form partial, no hidden-fallback field) — a
      # missing "checked" key on a submitted item means unchecked, not an
      # error.
      def self.from_params(content_params, _existing_content = {})
        items = ordered_array(content_params['items']).map do |item|
          { 'text' => item['text'].to_s, 'checked' => item['checked'] == '1' }
        end

        { 'items' => items }
      end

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
