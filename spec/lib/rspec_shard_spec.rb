# frozen_string_literal: true

require 'rails_helper'

# CI splits the suite across machines with bin/rspec-shard: a spec file that
# lands in no shard would silently stop running.
load Rails.root.join('bin/rspec-shard').to_s

RSpec.describe RspecShard do
  let(:files) { described_class.files }
  let(:shards) { described_class.split(files, 4) }

  it 'covers every spec file exactly once' do
    expect(shards.flatten).to match_array(Dir.glob('spec/**/*_spec.rb', base: Rails.root))
  end

  it 'leaves no shard empty and balances the estimated work' do
    loads = shards.map { |shard| shard.sum { |file| described_class.weight(file) } }

    expect(shards).to all(be_present)
    expect(loads.max - loads.min).to be <= files.map { |file| described_class.weight(file) }.max
  end

  it 'gives the same split on every machine' do
    expect(described_class.split(files.shuffle, 4)).to eq(shards)
  end

  it 'refuses a shard index outside 1..total' do
    [%w[0 4], %w[5 4], %w[1 0], %w[x 4], []].each do |args|
      expect { described_class.shard(args) }.to raise_error(ArgumentError)
    end
  end
end
