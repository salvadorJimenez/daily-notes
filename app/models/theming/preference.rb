# frozen_string_literal: true

module Theming
  # Wraps a raw theme cookie value and validates it against the allowed
  # theme names. Any value outside of the allowed set (missing, blank, or
  # malformed) safely resolves to `nil`, which tells the layout to omit the
  # explicit theme and let CSS `prefers-color-scheme` decide.
  class Preference
    ALLOWED_VALUES = %w[light dark].freeze

    attr_reader :value

    def initialize(raw_value)
      if raw_value.present? && ALLOWED_VALUES.exclude?(raw_value)
        Log.warn('malformed theme cookie ignored', raw_value: raw_value)
      end
      @value = ALLOWED_VALUES.include?(raw_value) ? raw_value : nil
    end

    def dark?
      value == 'dark'
    end

    def light?
      value == 'light'
    end
  end
end
