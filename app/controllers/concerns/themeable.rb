# frozen_string_literal: true

# Resolves the visitor's theme preference from the `theme` and
# `theme_intensity` cookies on every request and exposes it to views as
# `current_theme`. Keeps cookie parsing
# out of controllers/views entirely — it always talks to `Theming::Preference`.
module Themeable
  extend ActiveSupport::Concern

  included do
    before_action :set_theme
    helper_method :current_theme
  end

  private

  def set_theme
    @current_theme = Theming::Preference.new(cookies[:theme], cookies[:theme_intensity])
  end

  def current_theme
    @current_theme
  end
end
