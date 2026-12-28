# frozen_string_literal: true

require 'rails_helper'
require 'yaml'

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

  it 'refuses extra arguments' do
    expect { described_class.shard(%w[1 4 9]) }.to raise_error(ArgumentError)
  end

  # bin/rspec with no files runs the whole suite (or nothing, and passes).
  it 'refuses a shard with no files' do
    total = (files.size + 1).to_s

    expect { described_class.shard([total, total]) }.to raise_error(ArgumentError)
  end

  describe 'the CI workflow' do
    let(:workflow) { YAML.load_file(Rails.root.join('.github/workflows/ci.yml')) }

    it 'runs every shard of the total it passes to the script' do
      job = workflow.dig('jobs', 'test_shard')
      command = job['steps'].filter_map { |step| step['run'] }.grep(/rspec-shard/).first

      expect(job.dig('strategy', 'matrix', 'shard')).to eq((1..Integer(command[/\d+\z/], 10)).to_a)
    end

    it 'is green only when every shard passed' do
      gate = workflow.dig('jobs', 'test')

      expect(gate).to include('needs' => 'test_shard', 'if' => 'always()')
      expect(gate['steps'].first['run']).to eq('test "${{ needs.test_shard.result }}" = "success"')
    end

    # A shared group keeps a single pending run: a third push to main would
    # cancel the second one's checks.
    it 'gives every push to main its own concurrency group' do
      expect(workflow.dig('concurrency', 'group')).to include('github.run_id')
    end
  end
end
