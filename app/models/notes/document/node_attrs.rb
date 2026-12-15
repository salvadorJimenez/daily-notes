# frozen_string_literal: true

module Notes
  class Document
    # The per-node-type attr rules for `heading`, `taskItem` and
    # `codeBlock`, split out of Notes::Document to keep the validator class
    # small (the table cell/header rules live in the sibling CellAttrs
    # module). Each node carries EXACTLY its listed keys — Tiptap always
    # serializes every declared attr, so a missing one is a hand-crafted
    # shape and is rejected.
    module NodeAttrs
      # T3 (S6): the `codeBlock` language token the backtick input rule stores.
      LANGUAGE_PATTERN = /\A[A-Za-z0-9_+#.-]+\z/

      module_function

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
    end
  end
end
