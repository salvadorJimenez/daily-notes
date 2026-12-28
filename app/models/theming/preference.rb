# frozen_string_literal: true

module Theming
  # Wraps the raw theme cookie values and validates them against the allowed
  # ones. A theme outside of the allowed set (missing, blank, or malformed)
  # safely resolves to `nil`, which tells the layout to omit the explicit
  # theme and let CSS `prefers-color-scheme` decide. The warm theme's
  # intensity (boards-redesign B13) falls back to DEFAULT_INTENSITY.
  class Preference
    ALLOWED_VALUES = %w[light dark warm].freeze
    INTENSITIES = %w[soft medium strong].freeze
    DEFAULT_INTENSITY = 'medium'

    attr_reader :value, :intensity

    def initialize(raw_value, raw_intensity = nil)
      @value = allowed(raw_value, ALLOWED_VALUES, 'malformed theme cookie ignored')
      @intensity = allowed(raw_intensity, INTENSITIES, 'malformed theme_intensity cookie ignored') || DEFAULT_INTENSITY
    end

    def dark?
      value == 'dark'
    end

    def light?
      value == 'light'
    end

    def warm?
      value == 'warm'
    end

    private

    def allowed(raw_value, values, warning)
      return raw_value if values.include?(raw_value)

      Log.warn(warning, raw_value: raw_value) if raw_value.present?
      nil
    end
  end
end
