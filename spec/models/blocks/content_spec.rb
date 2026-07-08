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
end

RSpec.describe Blocks::Content::Heading, type: :model do
  it 'is valid with a text field' do
    expect(described_class.new({ 'text' => 'Section title' })).to be_valid
  end

  it 'is invalid without a text field' do
    expect(described_class.new({})).not_to be_valid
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
end
