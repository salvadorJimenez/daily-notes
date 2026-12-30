# frozen_string_literal: true

require 'rails_helper'

# WU5 folder/note CRUD (spec: notes-crud). Covers `POST /folders` (task
# 5.1), rename via `PATCH /folders/:id` (task 5.5), and the contents-aware
# delete confirmation + cascade destroy (task 5.7).
RSpec.describe 'Folders', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  describe 'POST /folders (spec: notes-crud "Inline folder creation")' do
    it 'creates a folder with the typed name and appends it via turbo_stream' do
      expect do
        post folders_path, params: { folder: { name: 'Trabajo' } }
      end.to change { user.folders.count }.by(1)

      expect(user.folders.last.name).to eq('Trabajo')
      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('action="append"')
      expect(response.body).to include('target="folder-list"')
      expect(response.body).to include('Trabajo')
    end

    it 'falls back to "Sin título" when submitted with an empty name' do
      post folders_path, params: { folder: { name: '' } }

      expect(user.folders.last.name).to eq('Sin título')
    end

    it 'renders the inline-edit-controlled row markup (regression: Stimulus identifier typo)' do
      post folders_path, params: { folder: { name: 'Trabajo' } }

      expect(response.body).to include('data-controller="collapse inline-edit"')
    end
  end

  describe 'PATCH /folders/:id (spec: notes-crud "Renaming a folder via context menu")' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }

    it "updates the folder's name" do
      patch folder_path(folder), params: { folder: { name: 'Proyectos' } }

      expect(folder.reload.name).to eq('Proyectos')
      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('Proyectos')
    end

    # data-loss-audit E3: what is half-typed in one of its notes stays.
    it 'replaces only the row and its rename field, never the notes' do
      patch folder_path(folder), params: { folder: { name: 'Proyectos' } }

      targets = response.body.scan(/<turbo-stream action="(\w+)" target="([^"]+)"/)
      expect(targets).to eq([['replace', "row_folder_#{folder.id}"], ['replace', "rename_folder_#{folder.id}"]])
    end

    it 'falls back to "Sin título" when renamed with an empty name (before_validation fires on update too)' do
      patch folder_path(folder), params: { folder: { name: '' } }

      expect(folder.reload.name).to eq('Sin título')
      expect(response.body).to include('Sin título')
    end
  end

  describe 'GET /folders/:id/confirm_delete (spec: notes-crud "Contents-aware delete confirmation copy")' do
    context 'when the folder is empty' do
      let!(:folder) { create(:folder, user: user, name: 'Vacía') }

      it 'renders the plain leaf-item copy' do
        get confirm_delete_folder_path(folder)

        expect(response.body).to include('Esta acción no se puede deshacer.')
      end

      it 'wraps the dialog in the delete-dialog turbo frame (regression: missing frame wrapper)' do
        get confirm_delete_folder_path(folder)

        expect(response.body).to include('turbo-frame id="delete-dialog"')
      end
    end

    context 'when the folder has 3 notes' do
      let!(:folder) { create(:folder, user: user, name: 'Trabajo') }

      before { create_list(:note, 3, folder: folder) }

      it 'renders the cascade copy with the exact note count' do
        get confirm_delete_folder_path(folder)

        expect(response.body).to include('Esta acción también eliminará sus 3 notas. No se puede deshacer.')
      end
    end
  end

  describe 'error handling on write failures (BLOCKER: no rescue/observability on create!/update!/destroy!)' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }

    it 'redirects with an alert and logs when folder creation fails at the DB level' do
      allow_any_instance_of(Folder).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      post folders_path, params: { folder: { name: 'Otra' } }

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end

    it 'redirects with an alert and logs when folder rename fails at the DB level' do
      allow_any_instance_of(Folder).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      patch folder_path(folder), params: { folder: { name: 'Proyectos' } }

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end

    it 'redirects with an alert and logs when folder deletion fails at the DB level' do
      # Stubbing `destroy!` wholesale bypasses the real cascade, so the
      # `set_folder_with_children` preload (needed by the real, unstubbed
      # cascade) is never actually consumed here — disable Bullet's
      # unused-eager-loading check for just this example rather than the
      # unrelated failure-handling behavior under test.
      Bullet.raise = false
      allow_any_instance_of(Folder).to receive(:destroy!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      delete folder_path(folder)

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
      expect(Folder.exists?(folder.id)).to be(true)
    ensure
      Bullet.raise = true
    end

    # CRITICAL fix (shared with TasksController/NotesController): the
    # delete-confirmation button lives inside `delete_confirmations/_dialog`'s
    # `delete-dialog` Turbo Frame. A real browser adds the `Turbo-Frame`
    # header automatically on that frame-scoped submission — simulate it
    # explicitly here, since a plain request spec has no browser JS to add
    # it for us. See `WriteFailureHandling#handle_write_failure`.
    it 're-renders the delete-dialog frame in place with a non-2xx status when frame-scoped, instead of redirecting' do
      Bullet.raise = false
      allow_any_instance_of(Folder).to receive(:destroy!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      delete folder_path(folder), headers: { 'Turbo-Frame' => 'delete-dialog' }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response).not_to be_redirect
      expect(response.body).to include('turbo-frame id="delete-dialog"')
      expect(Folder.exists?(folder.id)).to be(true)
    ensure
      Bullet.raise = true
    end
  end

  describe 'DELETE /folders/:id (spec: notes-crud "Confirming folder deletion removes its notes and blocks")' do
    let!(:folder) { create(:folder, user: user, name: 'Trabajo') }
    let!(:note1) { create(:note, folder: folder) }
    let!(:note2) { create(:note, folder: folder) }

    before do
      create(:block, :paragraph, note: note1)
      create(:block, :paragraph, note: note2)
    end

    it 'cascades: destroys the folder, its notes, and their blocks' do
      expect do
        delete folder_path(folder)
      end.to change(Folder, :count).by(-1)
                                   .and change(Note, :count).by(-2)
                                                            .and change(Block, :count).by(-2)

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('action="remove"')
    end
  end

  describe 'cross-user authorization (spec: notes-data-model "User-scoped data access")' do
    let!(:other_folder) { create(:folder, name: 'Ajena') }

    it 'returns 404 renaming another user\'s folder' do
      patch folder_path(other_folder), params: { folder: { name: 'Hijacked' } }

      expect(response).to have_http_status(:not_found)
      expect(other_folder.reload.name).not_to eq('Hijacked')
    end

    it 'returns 404 viewing another user\'s delete confirmation' do
      get confirm_delete_folder_path(other_folder)

      expect(response).to have_http_status(:not_found)
    end

    it 'returns 404 destroying another user\'s folder, and does not destroy it' do
      expect do
        delete folder_path(other_folder)
      end.not_to change(Folder, :count)

      expect(response).to have_http_status(:not_found)
    end
  end
end
