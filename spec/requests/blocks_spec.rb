# frozen_string_literal: true

require 'rails_helper'

# WU4 block CRUD (spec: note-editor, remainder — click-to-edit form +
# autosave-on-blur). Covers `POST /notes/:id/blocks` (create, task 4.1),
# `GET /blocks/:id/edit` + `PATCH /blocks/:id` (task 4.3), and cross-user
# authorization (task 4.7).
RSpec.describe 'Blocks', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de proyecto') }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  describe 'POST /notes/:id/blocks (spec: note-editor "New blocks append at the end")' do
    context 'when the note has no blocks yet' do
      it 'creates the block at position 0' do
        post note_blocks_path(note), params: { block_type: 'paragraph' }

        expect(note.blocks.sole.position).to eq(0)
      end
    end

    context 'when the note already has blocks at positions 0 and 1' do
      before do
        create(:block, :paragraph, note: note, position: 0)
        create(:block, :heading, note: note, position: 1)
      end

      it 'appends the new block at position = max + 1, regardless of type' do
        post note_blocks_path(note), params: { block_type: 'checklist' }

        new_block = note.blocks.order(:position).last
        expect(new_block.position).to eq(2)
        expect(new_block.block_type).to eq('checklist')
      end
    end

    %w[paragraph heading checklist bulleted_list table].each do |type|
      it "creates a blank #{type} block and appends it via turbo_stream" do
        expect do
          post note_blocks_path(note), params: { block_type: type }
        end.to change { note.blocks.count }.by(1)

        expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
        expect(response.body).to include('turbo-stream')
        expect(response.body).to include('action="append"')
        expect(response.body).to include('target="note-editor-blocks"')
      end
    end

    context 'when two concurrent creates race to compute the same next position' do
      it 'retries once and succeeds instead of raising a 500 on ActiveRecord::RecordNotUnique' do
        # A true two-connection race (two concurrent transactions both
        # computing the same `MAX(position)` before either commits) isn't
        # reproducible deterministically in this single-process/single-DB-
        # connection test setup without real threading, which would be
        # flaky. Instead, this stubs `Block#save` to raise
        # `ActiveRecord::RecordNotUnique` on its first call only — exactly
        # the failure `BlocksController#create`'s rescue is written to
        # handle — so the retry branch itself is exercised for real and
        # deterministically, not just asserted by reading the source.
        call_count = 0
        allow_any_instance_of(Block).to receive(:save).and_wrap_original do |method|
          call_count += 1
          raise ActiveRecord::RecordNotUnique, 'stub: unique index violation on (note_id, position)' if call_count == 1

          method.call
        end

        expect do
          post note_blocks_path(note), params: { block_type: 'heading' }
        end.to change { note.blocks.count }.by(1)

        expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
        expect(call_count).to eq(2)
      end

      it 'does not retry a second time and lets a repeated collision raise' do
        allow_any_instance_of(Block).to receive(:save)
          .and_raise(ActiveRecord::RecordNotUnique, 'stub: unique index violation on (note_id, position)')

        expect do
          post note_blocks_path(note), params: { block_type: 'heading' }
        end.to raise_error(ActiveRecord::RecordNotUnique)
      end
    end

    context 'with an unrecognized block_type (tampered/crafted request)' do
      it 'returns 422 instead of raising' do
        expect do
          post note_blocks_path(note), params: { block_type: 'bogus' }
        end.not_to(change { note.blocks.count })

        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'logs the rejection' do
        allow(Log).to receive(:warn)

        post note_blocks_path(note), params: { block_type: 'bogus' }

        expect(Log).to have_received(:warn).with('block create rejected: unknown block_type', block_type: 'bogus')
      end
    end
  end

  describe 'GET /blocks/:id/edit (spec: note-editor "Static render vs. click-to-edit form per block type")' do
    let!(:block) { create(:block, :paragraph, note: note, content: { 'text' => 'Original text' }) }

    it 'renders the edit form pre-filled with the current content, inside the block Turbo Frame' do
      get edit_block_path(block)

      expect(response.body).to include(%(id="block_#{block.id}"))
      expect(response.body).to include('Original text')
      expect(response.body).to include('<textarea')
    end
  end

  describe 'PATCH /blocks/:id (spec: note-editor "Autosave on blur, no explicit save button")' do
    context 'with valid content' do
      let!(:block) { create(:block, :paragraph, note: note, content: { 'text' => 'Old text' }) }

      it 'saves the new content and swaps back to the static render' do
        patch block_path(block), params: { block: { content: { text: 'Updated text' } } }

        expect(block.reload.content).to eq({ 'text' => 'Updated text' })
        expect(response.body).to include('Updated text')
        expect(response.body).not_to include('<textarea')
      end
    end

    context 'with malformed content that fails Blocks::Content::Table shape validation' do
      let!(:block) do
        create(:block, :table, note: note, content: { 'columns' => %w[A B C], 'rows' => [%w[a b c]] })
      end

      it 're-renders the edit form in-frame with an inline error, leaving the block unchanged' do
        # Only 2 of 3 columns submitted for the row — a malformed/tampered
        # request the normal form never produces, but the server must still
        # reject it rather than persist a shape-invalid row.
        patch block_path(block), params: { block: { content: { rows: { '0' => { '0' => 'x', '1' => 'y' } } } } }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include('block-form__error')
        expect(block.reload.content).to eq({ 'columns' => %w[A B C], 'rows' => [%w[a b c]] })
      end

      it 'logs the validation failure' do
        allow(Log).to receive(:warn)

        patch block_path(block), params: { block: { content: { rows: { '0' => { '0' => 'x', '1' => 'y' } } } } }

        expect(Log).to have_received(:warn).with('block update failed', block_id: block.id, errors: anything)
      end
    end
  end

  describe 'PATCH /notes/:note_id/blocks/reorder (spec: block-reorder, reorder-persistence)' do
    let!(:paragraph) { create(:block, :paragraph, note: note, position: 0) }
    let!(:heading) { create(:block, :heading, note: note, position: 1) }
    let!(:checklist) { create(:block, :checklist, note: note, position: 2) }
    let!(:bulleted_list) { create(:block, :bulleted_list, note: note, position: 3) }
    let!(:table) { create(:block, :table, note: note, position: 4) }

    context 'with a full reversed ordered_ids array' do
      it 'renumbers all 5 block types uniformly to the given order and returns 200' do
        reversed_order = [table.id, bulleted_list.id, checklist.id, heading.id, paragraph.id]

        patch reorder_note_blocks_path(note), params: { ids: reversed_order }

        expect(response).to have_http_status(:ok)
        expect(reversed_order.map { |id| Block.find(id).position }).to eq([0, 1, 2, 3, 4])
      end
    end

    context 'cross-user and membership-guard failures (spec: reorder-persistence "A failed reorder gives ' \
            'visible user feedback, never silent")' do
      let!(:other_note) { create(:note, folder: create(:folder, name: 'Ajena'), title: 'Secreto') }
      let!(:other_block) { create(:block, :paragraph, note: other_note, position: 0) }

      it 'returns 404 for another user\'s note, without redirecting' do
        patch reorder_note_blocks_path(other_note), params: { ids: [other_block.id] }

        expect(response).to have_http_status(:not_found)
        expect(response).not_to be_redirect
      end

      it 'returns non-2xx for a crafted ids array missing siblings, without redirecting or changing positions' do
        patch reorder_note_blocks_path(note), params: { ids: [paragraph.id, heading.id] } # missing 3 siblings

        expect(response).not_to be_successful
        expect(response).not_to be_redirect
        expect([paragraph, heading, checklist, bulleted_list, table].map { |b| b.reload.position })
          .to eq([0, 1, 2, 3, 4])
      end

      it 'returns non-2xx for an ids array containing a foreign block id, without redirecting' do
        patch reorder_note_blocks_path(note),
              params: { ids: [other_block.id, heading.id, checklist.id, bulleted_list.id, table.id] }

        expect(response).not_to be_successful
        expect(response).not_to be_redirect
      end
    end
  end

  describe 'cross-user authorization (spec: notes-data-model "User-scoped data access")' do
    let!(:other_note) do
      other_folder = create(:folder, name: 'Ajena')
      create(:note, folder: other_folder, title: 'Secreto')
    end
    let!(:other_block) { create(:block, :paragraph, note: other_note) }

    it 'returns 404 creating a block on another user\'s note' do
      post note_blocks_path(other_note), params: { block_type: 'paragraph' }

      expect(response).to have_http_status(:not_found)
    end

    it 'returns 404 editing another user\'s block' do
      get edit_block_path(other_block)

      expect(response).to have_http_status(:not_found)
    end

    it 'returns 404 updating another user\'s block, and does not change its content' do
      patch block_path(other_block), params: { block: { content: { text: 'Hijacked' } } }

      expect(response).to have_http_status(:not_found)
      expect(other_block.reload.content).not_to eq({ 'text' => 'Hijacked' })
    end
  end
end
