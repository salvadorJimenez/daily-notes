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
end
