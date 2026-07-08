# frozen_string_literal: true

require 'rails_helper'

RSpec.describe JsonLogFormatter do
  subject(:formatter) { described_class.new }

  let(:time) { Time.utc(2026, 1, 2, 3, 4, 5, 678_000) }

  it 'renders a plain string message as valid JSON with the expected keys' do
    line = formatter.call('INFO', time, nil, 'plain message')
    parsed = JSON.parse(line)

    expect(parsed['timestamp']).to eq('2026-01-02T03:04:05.678Z')
    expect(parsed['level']).to eq('INFO')
    expect(parsed['message']).to eq('plain message')
    expect(parsed['service']).to eq('daily_todo_list')
  end

  it 'merges a Hash message in as top-level JSON keys instead of nesting it' do
    line = formatter.call('ERROR', time, nil, { message: 'note save failed', note_id: 42, error: 'RecordInvalid' })
    parsed = JSON.parse(line)

    expect(parsed['message']).to eq('note save failed')
    expect(parsed['note_id']).to eq(42)
    expect(parsed['error']).to eq('RecordInvalid')
    expect(parsed['level']).to eq('ERROR')
  end

  it 'emits exactly one line per call' do
    line = formatter.call('INFO', time, nil, 'x')

    expect(line.count("\n")).to eq(1)
    expect(line).to end_with("\n")
  end
end
