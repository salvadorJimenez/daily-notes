# frozen_string_literal: true

require 'rails_helper'

# User request (odd/tasks/notes-sidebar-improvements.md, S13): above the note
# title, say which folder the note lives in, only for context.
RSpec.describe 'Note folder breadcrumb', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Proyectos 2026') }
  let!(:note) { create(:note, folder: folder, title: 'Plan de trabajo') }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  def breadcrumb_html
    response.body[%r{<nav[^>]*note-editor__breadcrumb[^>]*>.*?</nav>}m]
  end

  it 'shows the folder name above the note title' do
    get note_path(note)

    expect(breadcrumb_html).to include('Proyectos 2026')
    expect(response.body.index('note-editor__breadcrumb')).to be < response.body.index('note-editor__title-wrap')
  end

  it 'labels the breadcrumb for assistive technology' do
    get note_path(note)

    expect(breadcrumb_html).to include('aria-label="Carpeta de la nota"')
  end

  it 'escapes the folder name' do
    folder.update!(name: '<b>Carpeta</b>')

    get note_path(note)

    expect(breadcrumb_html).to include('&lt;b&gt;Carpeta&lt;/b&gt;')
    expect(breadcrumb_html).not_to include('<b>Carpeta</b>')
  end
end
