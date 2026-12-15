# frozen_string_literal: true

module Notes
  class Document
    # T5a (S4): the attr rules for `tableCell`/`tableHeader` nodes, split out
    # of Notes::Document to keep the validator class small. A cell carries
    # EXACTLY {"colspan", "rowspan", "colwidth"} — the attrs
    # editor.getJSON() serializes for every cell (ProseMirror serializes
    # every declared attr, so a cell WITHOUT the attrs key is a
    # hand-crafted shape and is rejected, like a taskItem without
    # `checked`). colspan/rowspan are positive integers capped at 50;
    # colwidth is nil (the default the editor serializes) or an array of
    # positive integers capped at 4000 each (one entry per spanned column,
    # set only by column resizing, which stays OFF in T5a).
    module CellAttrs
      MAX_CELL_SPAN = 50
      MAX_COLUMN_WIDTH = 4000

      module_function

      def valid?(attrs)
        return false unless attrs.is_a?(Hash) && attrs.keys.sort == %w[colspan colwidth rowspan]

        valid_span?(attrs['colspan']) && valid_span?(attrs['rowspan']) && valid_colwidth?(attrs['colwidth'])
      end

      def valid_span?(span)
        span.is_a?(Integer) && (1..MAX_CELL_SPAN).cover?(span)
      end

      def valid_colwidth?(colwidth)
        colwidth.nil? ||
          (colwidth.is_a?(Array) && colwidth.all? do |width|
            width.is_a?(Integer) && (1..MAX_COLUMN_WIDTH).cover?(width)
          end)
      end
    end
  end
end
