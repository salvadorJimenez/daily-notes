# frozen_string_literal: true

module Blocks
  module Content
    # Shape: { "columns" => ["Col 1", ...], "rows" => [["a", "b", ...], ...] }
    # Every row's length MUST match the columns length; all cells are plain text.
    class Table < Base
      # design.md "Migrations"/"Open Questions": row/column add-remove UI is
      # deferred — every table Block is created with a fixed 3x2 blank grid.
      def self.blank_content
        { 'columns' => ['Col 1', 'Col 2', 'Col 3'], 'rows' => [['', '', ''], ['', '', '']] }
      end

      # Columns are read-only in the edit form (spec: note-editor "table |
      # fixed grid of plain-text cells | per-cell text inputs, same
      # rows/columns" — only cell text is editable) so they are not
      # resubmitted; keep the block's existing columns untouched.
      def self.from_params(content_params, existing_content = {})
        rows = ordered_array(content_params['rows']).map { |row| ordered_array(row).map(&:to_s) }

        { 'columns' => existing_content['columns'], 'rows' => rows }
      end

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
