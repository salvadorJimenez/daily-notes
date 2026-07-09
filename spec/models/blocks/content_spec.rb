# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Blocks::Content, type: :model do
  describe '.for' do
    it 'dispatches to the matching PORO for each block_type' do
      {
        'paragraph' => Blocks::Content::Paragraph,
        'heading' => Blocks::Content::Heading,
        'checklist' => Blocks::Content::Checklist,
        'bulleted_list' => Blocks::Content::BulletedList,
        'table' => Blocks::Content::Table
      }.each do |block_type, klass|
        block = Block.new(block_type: block_type, content: {})

        expect(described_class.for(block)).to be_a(klass)
      end
    end
  end

  describe '.class_for' do
    it 'returns the PORO class for a block_type string, without needing a Block instance (WU4 create/update)' do
      expect(described_class.class_for('checklist')).to eq(Blocks::Content::Checklist)
      expect(described_class.class_for('table')).to eq(Blocks::Content::Table)
    end
  end
end

RSpec.describe Blocks::Content::Paragraph, type: :model do
  it 'is valid with a text field' do
    expect(described_class.new({ 'text' => 'hello' })).to be_valid
  end

  it 'is invalid without a text field' do
    content = described_class.new({})

    expect(content).not_to be_valid
    expect(content.errors[:content]).to be_present
  end

  it 'is invalid when content is not a hash' do
    expect(described_class.new(nil)).not_to be_valid
  end

  describe '.blank_content (WU4 block creation)' do
    it 'returns an empty text shape' do
      expect(described_class.blank_content).to eq({ 'text' => '' })
    end
  end

  describe '.from_params (WU4 block update coercion)' do
    it 'builds the text shape from submitted params' do
      expect(described_class.from_params({ 'text' => 'New text' })).to eq({ 'text' => 'New text' })
    end

    it 'coerces a missing text param to an empty string' do
      expect(described_class.from_params({})).to eq({ 'text' => '' })
    end
  end
end

RSpec.describe Blocks::Content::Heading, type: :model do
  it 'is valid with a text field' do
    expect(described_class.new({ 'text' => 'Section title' })).to be_valid
  end

  it 'is invalid without a text field' do
    expect(described_class.new({})).not_to be_valid
  end

  describe '.blank_content (WU4 block creation)' do
    it 'returns an empty text shape' do
      expect(described_class.blank_content).to eq({ 'text' => '' })
    end
  end

  describe '.from_params (WU4 block update coercion)' do
    it 'builds the text shape from submitted params' do
      expect(described_class.from_params({ 'text' => 'New heading' })).to eq({ 'text' => 'New heading' })
    end
  end
end

RSpec.describe Blocks::Content::BulletedList, type: :model do
  it 'is valid with an array of plain-text items' do
    expect(described_class.new({ 'items' => %w[milk eggs] })).to be_valid
  end

  it 'is invalid without an items array' do
    expect(described_class.new({})).not_to be_valid
  end

  it 'is invalid when items contains a non-string entry' do
    expect(described_class.new({ 'items' => ['milk', 2] })).not_to be_valid
  end

  describe '.blank_content (WU4 block creation)' do
    it 'returns an empty items array' do
      expect(described_class.blank_content).to eq({ 'items' => [] })
    end
  end

  describe '.from_params (WU4 block update coercion)' do
    it 'builds an ordered items array from indexed form params' do
      params = { 'items' => { '0' => 'First item', '1' => 'Second item' } }

      expect(described_class.from_params(params)).to eq({ 'items' => ['First item', 'Second item'] })
    end

    it 'coerces a missing items param to an empty array' do
      expect(described_class.from_params({})).to eq({ 'items' => [] })
    end
  end
end

RSpec.describe Blocks::Content::Checklist, type: :model do
  it 'is valid with an array of text/checked item hashes' do
    content = described_class.new({ 'items' => [{ 'text' => 'Buy milk', 'checked' => false }] })

    expect(content).to be_valid
  end

  it 'is invalid without an items array' do
    expect(described_class.new({})).not_to be_valid
  end

  it 'is invalid when an item is missing the checked flag' do
    content = described_class.new({ 'items' => [{ 'text' => 'Buy milk' }] })

    expect(content).not_to be_valid
  end

  describe '.blank_content (WU4 block creation)' do
    it 'returns an empty items array' do
      expect(described_class.blank_content).to eq({ 'items' => [] })
    end
  end

  describe '.from_params (WU4 block update coercion)' do
    it 'coerces the checkbox "1"/absent convention into real booleans, ordered by index' do
      params = {
        'items' => {
          '0' => { 'text' => 'Buy milk', 'checked' => '1' },
          '1' => { 'text' => 'Buy eggs' }
        }
      }

      expect(described_class.from_params(params)).to eq(
        {
          'items' => [
            { 'text' => 'Buy milk', 'checked' => true },
            { 'text' => 'Buy eggs', 'checked' => false }
          ]
        }
      )
    end

    it 'coerces a missing items param to an empty array' do
      expect(described_class.from_params({})).to eq({ 'items' => [] })
    end
  end
end

RSpec.describe Blocks::Content::Table, type: :model do
  it 'is valid when every row length matches the columns length' do
    content = described_class.new(
      {
        'columns' => ['Col 1', 'Col 2', 'Col 3'],
        'rows' => [%w[a b c], %w[d e f]]
      }
    )

    expect(content).to be_valid
  end

  it 'is invalid when columns is missing' do
    content = described_class.new({ 'rows' => [%w[a b c]] })

    expect(content).not_to be_valid
    expect(content.errors[:content]).to be_present
  end

  it 'is invalid when rows is missing' do
    content = described_class.new({ 'columns' => ['Col 1', 'Col 2', 'Col 3'] })

    expect(content).not_to be_valid
  end

  it 'is invalid when a row length does not match the columns length' do
    content = described_class.new(
      {
        'columns' => ['Col 1', 'Col 2', 'Col 3'],
        'rows' => [%w[a b]]
      }
    )

    expect(content).not_to be_valid
    expect(content.errors[:content]).to be_present
  end

  describe '.blank_content (WU4 block creation)' do
    it 'returns a fixed 3x2 blank grid (design.md: "fixed 3x2 on create")' do
      expect(described_class.blank_content).to eq(
        { 'columns' => ['Col 1', 'Col 2', 'Col 3'], 'rows' => [['', '', ''], ['', '', '']] }
      )
    end
  end

  describe '.from_params (WU4 block update coercion)' do
    it 'rebuilds rows from indexed params, ordered, keeping the columns unchanged (columns are not resubmitted)' do
      existing_content = { 'columns' => %w[A B], 'rows' => [%w[a b], %w[c d]] }
      params = { 'rows' => { '0' => { '0' => 'x', '1' => 'y' }, '1' => { '0' => 'c', '1' => 'd' } } }

      expect(described_class.from_params(params, existing_content)).to eq(
        { 'columns' => %w[A B], 'rows' => [%w[x y], %w[c d]] }
      )
    end
  end
end
