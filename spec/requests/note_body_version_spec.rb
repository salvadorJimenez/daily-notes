# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md T6: a body save based on a version that somebody
# else has since changed is refused (mcp-server specs S1 and S2).
RSpec.describe 'Note body versions', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user) }
  let!(:note) { create(:note, folder: folder, title: 'Plan') }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  def document(text)
    { 'type' => 'doc',
      'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => text }] }] }
  end

  def save(text, base: nil, session: nil, title: nil)
    attributes = { body: document(text), title: title }.compact
    params = { note: attributes, base_version: base, editor_session: session }.compact
    patch note_path(note), params: params.to_json,
                           headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json' }
  end

  def expect_saved(text, version)
    expect(response).to have_http_status(:no_content)
    expect(response.headers['X-Note-Body-Version']).to eq(version.to_s)
    expect(note.reload).to have_attributes(body: document(text), body_version: version)
  end

  def expect_refused(current_version)
    before = note.reload.attributes
    yield
    expect_conflict_answer(current_version)
    expect(note.reload.attributes).to eq(before)
  end

  def expect_conflict_answer(current_version)
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body).to eq('body_version' => current_version)
  end

  it 'accepts a save based on the current version' do
    save('uno', base: 1, session: 'aaaa')

    expect_saved('uno', 2)
  end

  it 'refuses a save based on a version another session changed, changing nothing' do
    save('de B', base: 1, session: 'bbbb')

    expect_refused(2) { save('de A', base: 1, session: 'aaaa') }
  end

  it 'refuses a save without a base version' do
    expect_refused(1) { save('sin base', session: 'aaaa') }
    expect_refused(1) { save('sin nada') }
  end

  it 'refuses a stale title and body together, keeping both' do
    save('de B', base: 1, session: 'bbbb')

    expect_refused(2) { save('de A', base: 1, session: 'aaaa', title: 'Título de A') }
    expect(note.reload.title).to eq('Plan')
  end

  # A flush on leaving while a save is in flight, or a retry after a lost answer:
  # the same editor still holds the version it started from.
  it 'accepts further saves from the last writer, which never learned the new version' do
    save('uno', base: 1, session: 'aaaa')
    save('uno dos', base: 1, session: 'aaaa')

    expect_saved('uno dos', 3)
  end

  it 'stops accepting the older version from an editor once another wrote' do
    save('uno', base: 1, session: 'aaaa')
    save('de B', base: 2, session: 'bbbb')

    expect_refused(3) { save('uno dos', base: 1, session: 'aaaa') }
  end

  it 'does not remember an editor after a write made without one' do
    save('uno', base: 1, session: 'aaaa')
    note.reload.update!(body: document('escrito por otro lado'))

    expect(note.body_version).to eq(3)
    expect_refused(3) { save('uno dos', base: 1, session: 'aaaa') }
  end

  it 'accepts the stored text again without a new version, whatever the base' do
    save('igual', base: 1, session: 'bbbb')

    save('igual', base: 1, session: 'aaaa')

    expect_saved('igual', 2)
  end

  it 'keeps the body version on a rename, so the open editor can still save' do
    patch note_path(note), params: { note: { title: 'Otro título' } }, as: :turbo_stream

    save('uno', base: 1, session: 'aaaa')

    expect_saved('uno', 2)
  end

  it 'still answers 422 to an invalid document, changing nothing' do
    patch note_path(note), params: { note: { body: { type: 'nope' } }, base_version: 1 }.to_json,
                           headers: { 'Content-Type' => 'application/json' }

    expect(response).to have_http_status(:unprocessable_content)
    expect(note.reload.body_version).to eq(1)
  end

  it 'renders the version on the note page, which Turbo must not cache' do
    save('uno', base: 1)

    get note_path(note)

    expect(response.body).to include('data-editor-body-version-value="2"')
    expect(response.body).to include('<meta name="turbo-cache-control" content="no-cache">')
  end
end
