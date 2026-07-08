# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Log do
  def captured_payload(method)
    payload = nil
    allow(Rails.logger).to receive(method) { |&block| payload = block.call }
    yield
    payload
  end

  it 'logs a bare string when no context is given' do
    payload = captured_payload(:info) { described_class.info('note editor opened') }

    expect(payload).to eq('note editor opened')
  end

  it 'yields message+context as a Hash when context is given' do
    payload = captured_payload(:info) { described_class.info('note created', note_id: 7, folder_id: 3) }

    expect(payload).to eq(message: 'note created', note_id: 7, folder_id: 3)
  end

  it 'routes .warn to Rails.logger.warn' do
    payload = captured_payload(:warn) { described_class.warn('slow query', duration_ms: 900) }

    expect(payload).to eq(message: 'slow query', duration_ms: 900)
  end

  it 'routes .debug to Rails.logger.debug' do
    payload = captured_payload(:debug) { described_class.debug('cache miss', key: 'notes/1') }

    expect(payload).to eq(message: 'cache miss', key: 'notes/1')
  end

  describe '.error' do
    it 'merges exception class and message into the context when given' do
      exception = ArgumentError.new('bad input')

      payload = captured_payload(:error) do
        described_class.error('block save failed', exception: exception, block_id: 9)
      end

      expect(payload).to eq(
        message: 'block save failed',
        block_id: 9,
        error: 'ArgumentError',
        error_message: 'bad input'
      )
    end

    it 'works without an exception, same as the other levels' do
      payload = captured_payload(:error) { described_class.error('validation failed', field: :title) }

      expect(payload).to eq(message: 'validation failed', field: :title)
    end
  end
end
