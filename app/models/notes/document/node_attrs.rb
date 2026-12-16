# frozen_string_literal: true

module Notes
  class Document
    # The per-node-type attr rules for `heading`, `taskItem`,
    # `codeBlock` and `callout`, split out of Notes::Document to keep the validator class
    # small (the table cell/header rules live in the sibling CellAttrs
    # module). Each node carries EXACTLY its listed keys — Tiptap always
    # serializes every declared attr, so a missing one is a hand-crafted
    # shape and is rejected.
    module NodeAttrs
      # T3 (S6): the `codeBlock` language token the backtick input rule stores.
      LANGUAGE_PATTERN = /\A[A-Za-z0-9_+#.-]+\z/

      # T6 (S4): the four callout statuses and the longest emoji the editor
      # stores (a pictogram plus an optional variation selector).
      CALLOUT_VARIANTS = %w[info exito advertencia error].freeze
      MAX_EMOJI_LENGTH = 2

      module_function

      # V5 (S5): `orderedList` carries only {"start" => 1..MAX, "type" => nil}
      # — the exact attrs Tiptap's OrderedList serializes (measured in the
      # browser): the typed `1. ` input rule stores the typed number in
      # `start` and `type` stays nil (a pasted <ol type="a"> is clamped to
      # nil by the editor, so anything else is a hand-made shape).
      MAX_ORDERED_LIST_START = 9999

      def valid_ordered_list?(attrs)
        return false unless attrs.is_a?(Hash) && attrs.keys.sort == %w[start type]
        return false unless attrs['type'].nil?

        attrs['start'].is_a?(Integer) && (1..MAX_ORDERED_LIST_START).cover?(attrs['start'])
      end

      # `heading` carries only {"level": 1..3} (S3: headings H1-H3, no free
      # font sizes).
      def valid_heading?(attrs)
        attrs.is_a?(Hash) && attrs.keys.sort == %w[level] &&
          attrs['level'].is_a?(Integer) && (1..3).cover?(attrs['level'])
      end

      # T3 (S4): `taskItem` carries only {"checked" => true|false} — a real
      # boolean.
      def valid_task_item?(attrs)
        attrs.is_a?(Hash) && attrs.keys.sort == %w[checked] && [true, false].include?(attrs['checked'])
      end

      # T3 (S6): `codeBlock` carries only {"language" => ...} — nil (the
      # editor's default for ```) or a 1..32 char token such as `ruby`,
      # `c++`, `c#` or `.net`, matching the language word the backtick
      # input rule stores.
      def valid_code_block?(attrs)
        return false unless attrs.is_a?(Hash) && attrs.keys.sort == %w[language]

        language = attrs['language']
        language.nil? ||
          (language.is_a?(String) && (1..32).cover?(language.length) && language.match?(LANGUAGE_PATTERN))
      end

      # T6 (S4): `callout` carries only {"variant" => one of the four
      # statuses, "emoji" => nil or a 1..2 character String}.
      def valid_callout?(attrs)
        return false unless attrs.is_a?(Hash) && attrs.keys.sort == %w[emoji variant]
        return false unless CALLOUT_VARIANTS.include?(attrs['variant'])

        emoji = attrs['emoji']
        emoji.nil? || (emoji.is_a?(String) && (1..MAX_EMOJI_LENGTH).cover?(emoji.length))
      end
    end
  end
end
