# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Theming::Preference, type: :model do
  describe '#value' do
    it 'returns "dark" for a raw cookie value of "dark"' do
      expect(described_class.new('dark').value).to eq('dark')
    end

    it 'returns "light" for a raw cookie value of "light"' do
      expect(described_class.new('light').value).to eq('light')
    end

    it 'returns nil when the cookie is missing (nil)' do
      expect(described_class.new(nil).value).to be_nil
    end

    it 'returns nil for a malformed/unexpected cookie value' do
      expect(described_class.new('blue').value).to be_nil
    end

    it 'returns nil for an empty string cookie value' do
      expect(described_class.new('').value).to be_nil
    end
  end

  describe 'logging' do
    it 'logs a warning for a present but malformed cookie value' do
      allow(Log).to receive(:warn)

      described_class.new('blue')

      expect(Log).to have_received(:warn).with('malformed theme cookie ignored', raw_value: 'blue')
    end

    it 'does not log when the cookie is simply missing (nil/blank, not malformed)' do
      allow(Log).to receive(:warn)

      described_class.new(nil)
      described_class.new('')

      expect(Log).not_to have_received(:warn)
    end

    it 'does not log for a valid cookie value' do
      allow(Log).to receive(:warn)

      described_class.new('dark')

      expect(Log).not_to have_received(:warn)
    end
  end

  describe '#dark?' do
    it 'is true when the value is "dark"' do
      expect(described_class.new('dark')).to be_dark
    end

    it 'is false when the value is "light"' do
      expect(described_class.new('light')).not_to be_dark
    end

    it 'is false when the value is missing/malformed' do
      expect(described_class.new(nil)).not_to be_dark
      expect(described_class.new('nonsense')).not_to be_dark
    end
  end

  describe '#light?' do
    it 'is true when the value is "light"' do
      expect(described_class.new('light')).to be_light
    end

    it 'is false when the value is "dark"' do
      expect(described_class.new('dark')).not_to be_light
    end

    it 'is false when the value is missing/malformed' do
      expect(described_class.new(nil)).not_to be_light
      expect(described_class.new('nonsense')).not_to be_light
    end
  end

  # Boards-redesign B13 (S16): the warm "Cálido" theme and its intensity.
  describe 'warm theme' do
    it 'accepts "warm" as a theme' do
      preference = described_class.new('warm')

      expect(preference.value).to eq('warm')
      expect(preference).to be_warm
      expect(preference).not_to be_dark
      expect(preference).not_to be_light
    end

    it 'is not warm for any other value' do
      ['light', 'dark', 'Warm', nil].each do |raw|
        expect(described_class.new(raw)).not_to be_warm
      end
    end

    it 'accepts the three intensities' do
      %w[soft medium strong].each do |intensity|
        expect(described_class.new('warm', intensity).intensity).to eq(intensity)
      end
    end

    it 'falls back to "medium" for a missing or malformed intensity' do
      [nil, '', 'fuerte', 'STRONG', ['strong']].each do |raw|
        expect(described_class.new('warm', raw).intensity).to eq('medium')
      end
    end

    it 'logs only a present but malformed intensity' do
      allow(Log).to receive(:warn)

      described_class.new('warm', nil)
      described_class.new('warm', '')
      described_class.new('warm', 'soft')
      expect(Log).not_to have_received(:warn)

      described_class.new('warm', 'loud')
      expect(Log).to have_received(:warn).with('malformed theme_intensity cookie ignored', raw_value: 'loud')
    end
  end
end
