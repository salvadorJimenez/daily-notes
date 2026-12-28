# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B13 (S16 "un tema para vista cansada tipo amarillo calido
# configurable"): the warm theme's tokens at its three intensities. Every
# text/background pair the stylesheets use must keep AA contrast (4.5:1).
RSpec.describe 'warm theme tokens' do
  css = Rails.root.join('app/assets/stylesheets/theme.css').read.gsub(%r{/\*.*?\*/}m, '')

  blocks = css.scan(/([^{};]+)\{([^{}]*)\}/).to_h do |selector, body|
    [selector.strip, body.scan(/(--[\w-]+):\s*(#\h{6})/).to_h]
  end

  # "medium" is also what a warm page shows with no valid intensity.
  intensities = {
    'soft' => ':root[data-theme="warm"][data-theme-intensity="soft"]',
    'medium' => ':root[data-theme="warm"]',
    'strong' => ':root[data-theme="warm"][data-theme-intensity="strong"]'
  }.transform_values { |selector| blocks.fetch(selector, {}) }

  labels = %w[red amber green blue violet gray]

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

  def mix(front, back, share) = front.zip(back).map { |f, b| (f * share) + (b * (1 - share)) }

  def rgb(tokens, name) = channels(tokens.fetch("--color-#{name}"))

  intensities.each do |intensity, tokens|
    describe "at the #{intensity} intensity" do
      it 'defines every color token of the light theme' do
        expect(tokens.keys).to match_array(blocks.fetch(':root').keys)
      end

      it 'keeps every text color readable on the page, surface and inset backgrounds' do
        %w[text secondary tertiary accent accent-hover error error-strong success-strong].each do |text|
          %w[background surface inset].each do |background|
            ratio = contrast(rgb(tokens, text), rgb(tokens, background))
            expect(ratio).to be >= 4.5, "#{text} on #{background}: #{ratio.round(2)}"
          end
        end
      end

      it 'keeps the text on filled buttons and flashes readable' do
        { 'on-accent' => %w[accent accent-hover], 'on-danger' => %w[error-strong],
          'on-success' => %w[success-strong] }.each do |text, fills|
          fills.each do |fill|
            ratio = contrast(rgb(tokens, text), rgb(tokens, fill))
            expect(ratio).to be >= 4.5, "#{text} on #{fill}: #{ratio.round(2)}"
          end
        end
        # The delete confirmation button fades to 90% over the dialog on hover.
        faded = %w[on-danger error-strong].map { |name| mix(rgb(tokens, name), rgb(tokens, 'surface'), 0.9) }
        expect(contrast(*faded)).to be >= 4.5
      end

      it 'keeps the text of a faded Done card readable' do
        page = rgb(tokens, 'background')
        fill = mix(rgb(tokens, 'surface'), page, 0.85)

        %w[text secondary success-strong].each do |name|
          ratio = contrast(mix(rgb(tokens, name), page, 0.85), fill)
          expect(ratio).to be >= 4.5, "#{name} on a Done card: #{ratio.round(2)}"
        end
      end

      it 'keeps the text of the note callouts readable' do
        %w[accent success warning error].each do |tint|
          fill = mix(rgb(tokens, tint), rgb(tokens, 'surface'), 0.16)

          expect(contrast(rgb(tokens, 'text'), fill)).to be >= 4.5, "text on the #{tint} callout"
        end
      end

      it 'keeps the label colors readable, also on a Done card' do
        page = rgb(tokens, 'background')

        labels.each do |color|
          text = rgb(tokens, "label-#{color}")
          fill = rgb(tokens, "label-#{color}-bg")

          expect(contrast(text, fill)).to be >= 4.5, "#{color} label"
          expect(contrast(mix(text, page, 0.85), mix(fill, page, 0.85))).to be >= 4.5, "faded #{color} label"
        end
      end

      it 'is a warm, yellowish light palette' do
        %w[background surface inset].each do |name|
          r, g, b = rgb(tokens, name)

          expect(r).to be >= g
          expect(g - b).to be >= 8
          expect(luminance([r, g, b])).to be > 0.55
        end
      end
    end
  end

  it 'gets warmer and dimmer from soft to strong, and is never pure white' do
    backgrounds = intensities.values.map { |tokens| rgb(tokens, 'background') }

    light = backgrounds.map { |color| luminance(color) }

    expect(light).to eq(light.sort.reverse)
    expect(backgrounds.map { |r, _g, b| r - b }).to eq(backgrounds.map { |r, _g, b| r - b }.sort)
    expect(backgrounds.uniq.size).to eq(3)
    expect(intensities.values.pluck('--color-surface')).not_to include('#FFFFFF')
  end

  # A warm page on a computer set to dark mode must not pick up dark colors.
  it 'keeps the OS dark mode rules of every stylesheet away from warm pages' do
    offenders = Rails.root.glob('app/assets/stylesheets/**/*.css').flat_map do |path|
      path.read.gsub(%r{/\*.*?\*/}m, '').scan(/:root:not\([^)]*\)/).grep_v(/data-theme="warm"/)
          .map { |selector| "#{path.basename}: #{selector}" }
    end

    expect(offenders).to eq([])
  end
end
