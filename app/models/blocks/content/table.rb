# frozen_string_literal: true

module Blocks
  module Content
    # Shape: { "columns" => ["Col 1", ...], "rows" => [["a", "b", ...], ...] }
    # Every row's length MUST match the columns length; all cells are plain text.
    class Table < Base
      private

      def validate_shape
        columns = content['columns']
        rows = content['rows']

        return errors.add(:content, 'must include a "columns" array') unless columns.is_a?(Array)
        return errors.add(:content, 'must include a "rows" array') unless rows.is_a?(Array)

        validate_rows(columns, rows)
      end

      def validate_rows(columns, rows)
        rows.each do |row|
          unless row.is_a?(Array) && row.length == columns.length && row.all?(String)
            errors.add(:content, 'each row must be a plain-text array matching the columns length')
            break
          end
        end
      end
    end
  end
end
