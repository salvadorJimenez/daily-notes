# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B5: the six label colors are theme tokens whose text must
# keep AA contrast (4.5:1) in every scope of theme.css, also on a Done card,
# which is faded to 85% over the page (board_view.css).
RSpec.describe 'label color tokens' do
  css = Rails.root.join('app/assets/stylesheets/theme.css').read.gsub(%r{/\*.*?\*/}m, '')

  # The declarations of each theme scope, by selector.
  blocks = css.scan(/([^{};]+)\{([^{}]*)\}/).to_h do |selector, body|
    [selector.strip, body.scan(/(--[\w-]+):\s*(#\h{6})/).to_h]
  end

  scopes = {
    'light default' => blocks.fetch(':root'),
    'system dark' => blocks.fetch(':root:not([data-theme="light"], [data-theme="warm"])'),
    'dark override' => blocks.fetch(':root[data-theme="dark"]'),
    'light override' => blocks.fetch(':root[data-theme="light"]')
  }

  def channels(hex) = hex.delete('#').scan(/../).map { |pair| pair.to_i(16) }

  def luminance(rgb)
    r, g, b = rgb.map do |value|
      v = value / 255.0
      v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055)**2.4
    end
    (0.2126 * r) + (0.7152 * g) + (0.0722 * b)
  end

  def contrast(one, two)
    low, high = [luminance(one), luminance(two)].sort
    (high + 0.05) / (low + 0.05)
  end

  def faded(rgb, over) = rgb.zip(over).map { |front, back| (front * 0.85) + (back * 0.15) }

  scopes.each do |scope, tokens|
    %w[red amber green blue violet gray].each do |color|
      it "keeps #{color} readable in the #{scope} scope" do
        text = channels(tokens.fetch("--color-label-#{color}"))
        fill = channels(tokens.fetch("--color-label-#{color}-bg"))
        page = channels(tokens.fetch('--color-background'))

        expect(contrast(text, fill)).to be >= 4.5
        expect(contrast(faded(text, page), faded(fill, page))).to be >= 4.5
      end
    end
  end
end
