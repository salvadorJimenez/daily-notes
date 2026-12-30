# frozen_string_literal: true

require 'rails_helper'

# WU2 board-view (spec: board-view "Inline quick-add for task cards per
# column"). Covers `POST /columns/:id/tasks` (task 2.9) — name-only fast
# path, no modal (the full detail modal is WU3's `tasks#show`).
RSpec.describe 'Tasks', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:column) { board.columns.find_by(name: 'To Do') }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  def count_stream(column, count)
    %(action="update" target="column-#{column.id}-count"><template>#{count}</template>)
  end

  describe 'POST /columns/:id/tasks' do
    it 'creates a name-only task with a blank description, appended at the end' do
      create(:task, column: column, name: 'Existing 1')
      create(:task, column: column, name: 'Existing 2')

      expect do
        post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }
      end.to change { column.tasks.count }.by(1)

      task = column.tasks.order(:position).last
      expect(task.name).to eq('Revisar PR')
      expect(task.description).to be_blank
      expect(task.position).to eq(2)
    end

    it "appends via turbo_stream into the column's task list" do
      post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include("target=\"column-#{column.id}-tasks\"")
      expect(response.body).to include('Revisar PR')
    end

    it 'falls back to "Sin título" when submitted with an empty name' do
      post column_tasks_path(column), params: { task: { name: '' } }

      expect(column.tasks.order(:position).last.name).to eq('Sin título')
    end
  end

  # boards-redesign B10 (S10): the in-place composer keeps itself open, so the
  # response only appends the card and refreshes the column's count.
  describe 'POST /columns/:id/tasks from the composer (B10)' do
    let(:turbo) { { Accept: 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' } }

    it 'updates the column count without replacing the composer or closing a dialog' do
      create(:task, column: column)

      post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }, headers: turbo

      expect(response.body).to include(%(action="update" target="column-#{column.id}-count"><template>2</template>))
      expect(response.body).not_to include(%(target="add-task-#{column.id}"))
      expect(response.body).not_to include('target="task-detail-dialog"')
    end

    it 'saves a multiline name as a single line' do
      post column_tasks_path(column), params: { task: { name: "Uno \r\n  dos\ntres" } }, headers: turbo

      expect(column.tasks.order(:position).last.name).to eq('Uno dos tres')
    end

    it 'answers a write failure with 422 instead of redirecting' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')

      post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }, headers: turbo

      expect(response).to have_http_status(:unprocessable_content)
      expect(column.tasks.count).to eq(0)
    end
  end

  # boards-redesign B10: "Más opciones" opens a creation dialog; nothing is
  # created until it is saved.
  describe 'GET /columns/:id/tasks/new' do
    it 'renders the creation dialog prefilled with the name and column, creating nothing' do
      expect do
        get new_column_task_path(column, name: 'Con detalle')
      end.not_to change(Task, :count)

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      form = page.at_css('turbo-frame#task-detail-dialog form')
      expect(form['action']).to eq(column_tasks_path(column))
      expect(form.at_css('input[name="task[name]"]')['value']).to eq('Con detalle')
      expect(form.at_css('select[name="task[column_id]"] option[selected]').text).to eq('To Do')
      expect(form.css('select[name="task[column_id]"] option').map(&:text)).to eq(['To Do', 'In Progress', 'Done'])
    end

    it "returns 404 for another user's column" do
      get new_column_task_path(create(:board, name: 'Ajeno').columns.first)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /columns/:id/tasks from the creation dialog (B10)' do
    let!(:done) { board.columns.find_by(name: 'Done') }
    let(:token) { 'ab12cd34ef56ab78' }
    let(:headers) do
      { 'Turbo-Frame' => 'task-detail-dialog',
        Accept: 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' }
    end

    it 'creates the task in the chosen column, updates its count and closes the dialog that sent it' do
      post column_tasks_path(column),
           params: { dialog_token: token, task: { name: 'Revisar PR', description: 'Hoy', column_id: done.id } },
           headers: headers

      expect(done.tasks.reload.map(&:name)).to eq(['Revisar PR'])
      expect(done.tasks.first.description).to eq('Hoy')
      expect(column.tasks.count).to eq(0)
      expect(response.body).to include(%(action="append" target="column-#{done.id}-tasks"))
      expect(response.body).to include(%(action="update" target="column-#{done.id}-count"><template>1</template>))
      expect(response.body).to include(%(action="remove" target="task-dialog-#{token}"))
      expect(response.body).not_to include('target="task-detail-dialog"')
    end

    # data-loss-audit E1: a failed save is rendered again as the same dialog.
    it 'renders the dialog again with its token after a failed save' do
      allow_any_instance_of(Task).to receive(:save!).and_raise(ActiveRecord::StatementInvalid, 'stub')

      post column_tasks_path(column),
           params: { dialog_token: token, task: { name: 'X', column_id: done.id } }, headers: headers

      expect(response.parsed_body.at_css('dialog')['id']).to eq("task-dialog-#{token}")
    end

    it 'returns 404 for a column of another board, even one the user owns' do
      foreign = create(:board, user: user).columns.first

      expect do
        post column_tasks_path(column), params: { task: { name: 'X', column_id: foreign.id } }, headers: headers
      end.not_to change(Task, :count)

      expect(response).to have_http_status(:not_found)
    end

    it "returns 404 for another user's column" do
      foreign = create(:board, name: 'Ajeno').columns.first

      expect do
        post column_tasks_path(column), params: { task: { name: 'X', column_id: foreign.id } }, headers: headers
      end.not_to change(Task, :count)

      expect(response).to have_http_status(:not_found)
    end

    it 're-renders the dialog with the typed values and a 422 on a write failure' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')

      post column_tasks_path(column),
           params: { task: { name: 'Falla', description: 'Sigue', column_id: done.id } }, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      page = response.parsed_body
      expect(page.at_css('input[name="task[name]"]')['value']).to eq('Falla')
      expect(page.at_css('textarea[name="task[description]"]').text.strip).to eq('Sigue')
      expect(page.at_css('option[selected]').text).to eq('Done')
      expect(page.at_css('.task-detail-dialog__error')['hidden']).to be_nil
    end
  end

  describe 'cross-user authorization' do
    let!(:other_board) { create(:board, name: 'Ajeno') }
    let!(:other_column) { other_board.columns.first }

    it "returns 404 creating a task on another user's column" do
      expect do
        post column_tasks_path(other_column), params: { task: { name: 'Hijacked' } }
      end.not_to(change { other_column.tasks.count })

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'concurrent create race (spec: design.md shared position race-retry, mirrors BlocksController)' do
    it 'retries once and succeeds instead of losing the write on ActiveRecord::RecordNotUnique' do
      # Mirrors the Block regression test in spec/requests/blocks_spec.rb — a
      # true two-connection race isn't reproducible deterministically here,
      # so stub `Task#save!` to raise `ActiveRecord::RecordNotUnique` on its
      # first call only, exercising `PositionRetryable`'s retry branch for
      # real.
      call_count = 0
      allow_any_instance_of(Task).to receive(:save!).and_wrap_original do |method|
        call_count += 1
        raise ActiveRecord::RecordNotUnique, 'stub: unique index violation on (column_id, position)' if call_count == 1

        method.call
      end

      expect do
        post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }
      end.to change { column.tasks.count }.by(1)

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(call_count).to eq(2)
    end

    it 'does not retry a second time and lets a repeated collision fall through to the write-failure rescue' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::RecordNotUnique, 'stub: unique index violation on (column_id, position)')
      allow(Log).to receive(:warn)

      expect do
        post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }
      end.not_to(change { column.tasks.count })

      expect(response).to redirect_to(board_path(column.board))
      expect(flash[:alert]).to be_present
    end
  end

  describe 'error handling on write failures (BLOCKER: no test coverage on the WriteFailureHandling rescue path)' do
    it 'redirects back to the board (not root_path) with an alert and logs when task creation fails at the DB level' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      post column_tasks_path(column), params: { task: { name: 'Revisar PR' } }

      expect(response).to redirect_to(board_path(column.board))
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end
  end

  # WU3 task-detail (spec: task-detail "Task Detail modal opens pre-filled",
  # "Column field lists the board's own columns"). Covers `GET /tasks/:id`
  # (task 3.1) — the modal loads into the always-present `task-detail-dialog`
  # Turbo Frame, pre-filled with the task's current name/description, and a
  # Column `<select>` scoped to the task's own board (never a system-wide
  # Column list).
  describe 'GET /tasks/:id (spec: task-detail "Task Detail modal opens pre-filled")' do
    let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
    let!(:task) { create(:task, column: column, name: 'Revisar PR', description: 'Ver comentarios') }

    it 'renders into the task-detail-dialog Turbo Frame, pre-filled with name/description' do
      get task_path(task)

      doc = response.parsed_body
      expect(doc.at_css('turbo-frame#task-detail-dialog')).to be_present
      expect(doc.at_css('input[name="task[name]"]')&.[]('value')).to eq('Revisar PR')
      expect(doc.at_css('textarea[name="task[description]"]')&.text).to eq('Ver comentarios')
    end

    it "offers exactly the task's own board columns, in position order, with the current column pre-selected" do
      get task_path(task)

      doc = response.parsed_body
      select_node = doc.at_css('select[name="task[column_id]"]')
      option_names = select_node.css('option').map(&:text)
      selected_value = select_node.at_css('option[selected]')&.[]('value')

      expect(option_names).to eq(['To Do', 'In Progress', 'Done'])
      expect(selected_value).to eq(column.id.to_s)
    end

    it "does not offer another board's columns" do
      other_board = create(:board, user: user, name: 'Ajeno propio')

      get task_path(task)

      doc = response.parsed_body
      option_values = doc.at_css('select[name="task[column_id]"]').css('option').pluck('value')

      expect(option_values).not_to include(*other_board.columns.pluck(:id).map(&:to_s))
    end
  end

  describe "GET /tasks/:id for another user's task" do
    let!(:other_task) { create(:task, column: create(:board).columns.first) }

    it 'returns 404, not the other user\'s task' do
      get task_path(other_task)

      expect(response).to have_http_status(:not_found)
    end
  end

  # WU4 boards-crud cross-user authorization sweep (task 4.11) — closes a
  # coverage gap left over from WU3: `PATCH /tasks/:id` (both the full modal
  # Save and the WU4 context-menu rename share this action) was never
  # directly tested against another user's task, only `GET show` and
  # `DELETE destroy` were. `set_task`'s `current_user.tasks.find` scoping
  # already covers this correctly (built in WU3) — this closes the gap in
  # coverage, not a new implementation.
  describe "PATCH /tasks/:id for another user's task" do
    let!(:other_task) { create(:task, column: create(:board).columns.first, name: 'Ajena') }

    it "returns 404, does not rename the other user's task" do
      patch task_path(other_task), params: { task: { name: 'Hijacked' } }

      expect(response).to have_http_status(:not_found)
      expect(other_task.reload.name).not_to eq('Hijacked')
    end
  end

  # WU3 task-detail (spec: task-detail "Changing and saving the Column field
  # moves the task", "Saving without changing the column leaves it
  # unchanged"). Covers `PATCH /tasks/:id` (task 3.3) — explicit Save (no
  # autosave-on-blur, unlike note-editor's Blocks).
  describe 'PATCH /tasks/:id (spec: task-detail "explicit Save")' do
    let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
    let!(:task) { create(:task, column: column, name: 'Revisar PR', description: 'Ver comentarios') }

    it 'updates name and description via explicit Save, without touching the column' do
      patch task_path(task), params: { task: { name: 'Revisar PR (v2)', description: 'Listo', column_id: column.id } }

      task.reload
      expect(task.name).to eq('Revisar PR (v2)')
      expect(task.description).to eq('Listo')
      expect(task.column_id).to eq(column.id)
    end

    it "leaves the task's position within its column unchanged when only editing description" do
      first_sibling = create(:task, column: column, name: 'Older sibling')
      task.update!(position: 5)

      patch task_path(task),
            params: { task: { name: task.name, description: 'Solo cambio la descripción', column_id: column.id } }

      expect(task.reload.position).to eq(5)
      expect(first_sibling.reload.position).not_to eq(task.reload.position)
    end

    it 'moves the task to the selected column, re-appended at the end (position = nil re-append)' do
      create_list(:task, 2, column: in_progress)

      patch task_path(task),
            params: { task: { name: task.name, description: task.description, column_id: in_progress.id } }

      task.reload
      expect(task.column_id).to eq(in_progress.id)
      expect(task.position).to eq(in_progress.tasks.maximum(:position))
    end

    it 'replaces the task card via turbo_stream and closes only the dialog that sent the save' do
      patch task_path(task),
            params: { dialog_token: 'ab12cd34ef56ab78',
                      task: { name: 'Revisar PR (v2)', description: task.description, column_id: column.id } }

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('Revisar PR (v2)')
      expect(response.body).to include('<turbo-stream action="remove" target="task-dialog-ab12cd34ef56ab78">')
      expect(response.body).not_to include('target="task-detail-dialog"')
    end

    it 'closes no dialog for a token that is not one' do
      patch task_path(task), params: { dialog_token: '"><x', task: { name: 'Uno', column_id: column.id } }

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('action="remove"')
    end

    # data-loss-audit F4: the dialog sends the column it was opened with.
    it 'keeps a move made since the dialog was opened when the column was not changed there' do
      task.update!(column: in_progress, position: 0)

      patch task_path(task),
            params: { column_was: column.id, task: { name: 'Tras moverla', column_id: column.id } }

      expect(task.reload).to have_attributes(column_id: in_progress.id, name: 'Tras moverla')
    end

    it 'moves the task when another column was chosen in the dialog' do
      patch task_path(task), params: { column_was: column.id, task: { name: task.name, column_id: in_progress.id } }

      expect(task.reload.column_id).to eq(in_progress.id)
    end

    it 'keeps the column the dialog was opened with when a failed save renders it again' do
      allow_any_instance_of(Task).to receive(:save!).and_raise(ActiveRecord::StatementInvalid, 'stub')

      patch task_path(task), params: { column_was: column.id, task: { name: 'X', column_id: in_progress.id } },
                             headers: { 'Turbo-Frame' => 'task-detail-dialog' }

      expect(response.parsed_body.at_css('input[name="column_was"]')['value']).to eq(column.id.to_s)
    end

    # spec: task-detail move mechanism — the cheaper, more deterministic
    # layer to pin the actual DOM-relocation behavior at (the system spec
    # only proves it visually; this proves the response body itself carries
    # both a `remove` of the old card AND an `append` into the new column's
    # list, not just a `replace`).
    it 'moving to a different column emits a remove (old card) + an append (new column list) turbo_stream pair' do
      patch task_path(task),
            params: { task: { name: task.name, description: task.description, column_id: in_progress.id } }

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to match(/<turbo-stream action="remove" target="task_#{task.id}">/)
      expect(response.body).to match(/<turbo-stream action="append" target="column-#{in_progress.id}-tasks">/)
      expect(response.body).to include(task.name)
    end

    it 'moving to a different column updates the count of both columns' do
      create(:task, column: column)

      patch task_path(task),
            params: { task: { name: task.name, description: task.description, column_id: in_progress.id } }

      expect(response.body).to include(count_stream(column, 1))
      expect(response.body).to include(count_stream(in_progress, 1))
    end

    it 'leaves the counts alone when the column does not change (Save or card rename)' do
      patch task_path(task), params: { task: { name: 'Uno', description: task.description, column_id: column.id } }
      expect(response.body).not_to include("column-#{column.id}-count")

      patch task_path(task), params: { task: { name: 'Dos' } }
      expect(response.body).not_to include("column-#{column.id}-count")
      expect(response.body).not_to include('target="task-detail-dialog"')
    end
  end

  # WU3 task-detail (spec: task-detail move mechanism, design.md decision #4
  # "Column move" — cross-board move guard). Covers task 3.5/3.6: a crafted
  # `column_id` for a column on ANOTHER board — even one the same user also
  # owns — must be rejected, never silently succeed.
  describe 'PATCH /tasks/:id cross-board move guard' do
    let!(:task) { create(:task, column: column, name: 'Revisar PR') }
    let!(:other_board) { create(:board, user: user, name: 'Otro tablero propio') }
    let!(:foreign_column) { other_board.columns.first }

    it 'returns 404 for a column_id belonging to a DIFFERENT board, even one the same user owns' do
      patch task_path(task),
            params: { task: { name: task.name, description: task.description, column_id: foreign_column.id } }

      expect(response).to have_http_status(:not_found)
    end

    it 'does not move the task to the foreign column' do
      patch task_path(task),
            params: { task: { name: task.name, description: task.description, column_id: foreign_column.id } }

      expect(task.reload.column_id).to eq(column.id)
    end

    it 'logs the denied cross-board move attempt' do
      allow(Log).to receive(:warn)

      patch task_path(task),
            params: { task: { name: task.name, description: task.description, column_id: foreign_column.id } }

      expect(Log).to have_received(:warn).with('record not found', message: anything, path: anything)
    end
  end

  # WU3 task-detail (spec: task-detail "Persistent delete link in the modal
  # footer"). Covers task 3.7 — "Eliminar tarea" reuses the generic
  # delete_confirmations/_dialog two-step (GET confirm_delete renders the
  # dialog, DELETE removes the task and closes both dialog frames).
  describe 'Eliminar tarea (spec: task-detail "Persistent delete link in the modal footer")' do
    let!(:task) { create(:task, column: column, name: 'Revisar PR') }

    describe 'GET /tasks/:id/confirm_delete' do
      it 'renders the plain (leaf) delete confirmation copy, naming the task' do
        get confirm_delete_task_path(task)

        expect(response.body).to include('delete-dialog')
        expect(response.body).to include('Revisar PR')
        expect(response.body).to include('Esta acción no se puede deshacer.')
      end
    end

    describe "GET /tasks/:id/confirm_delete for another user's task" do
      let!(:other_task) { create(:task, column: create(:board).columns.first, name: 'Ajena') }

      it "returns 404, not the other user's delete confirmation" do
        get confirm_delete_task_path(other_task)

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include(other_task.name)
      end
    end

    describe 'DELETE /tasks/:id' do
      it 'destroys the task' do
        expect { delete task_path(task) }.to change(Task, :count).by(-1)
      end

      it "removes the card and closes the delete dialog and the task's own dialog via turbo_stream" do
        delete task_path(task)

        expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
        expect(response.body).to include('target="delete-dialog"')
        expect(response.body).to include(%(targets=".task-detail-dialog[data-task-id=&#39;#{task.id}&#39;]"))
        expect(response.body).not_to include('target="task-detail-dialog"')
      end

      it "updates the column's count" do
        create(:task, column: column)

        delete task_path(task)

        expect(response.body).to include(count_stream(column, 1))
      end
    end

    describe "DELETE /tasks/:id for another user's task" do
      let!(:other_task) { create(:task, column: create(:board).columns.first) }

      it "returns 404, does not destroy the other user's task" do
        expect { delete task_path(other_task) }.not_to change(Task, :count)

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  # CRITICAL fix: both the Task Detail Save form (inside `task-detail-dialog`)
  # and the reused delete confirmation (inside `delete-dialog`) are
  # Turbo-Frame-scoped. `fetch()` transparently follows a redirect, so a
  # frame-scoped submission that gets `handle_write_failure`'s old
  # `redirect_to ... alert: ...` behavior only ever sees the FINAL 200
  # response — Turbo reports `event.detail.success == true`, and
  # `dialog_controller.js#showError()` never fires, silently discarding the
  # user's edit/delete. A real frame-scoped request always carries the
  # `Turbo-Frame` header (added automatically by Turbo's frame JS), which is
  # what `turbo_frame_request?` keys off — simulate it explicitly here since
  # a plain request spec has no browser JS to add it for us.
  describe 'error handling on write failures for the frame-scoped Save/Delete (spec: task-detail)' do
    let!(:task) { create(:task, column: column, name: 'Revisar PR', description: 'Ver comentarios') }

    describe 'PATCH /tasks/:id (Task Detail Save, frame-scoped)' do
      it 're-renders the task-detail-dialog frame in place with a non-2xx status instead of redirecting' do
        allow_any_instance_of(Task).to receive(:save!)
          .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
        allow(Log).to receive(:warn)

        patch task_path(task),
              params: { task: { name: 'Nuevo nombre', description: task.description, column_id: column.id } },
              headers: { 'Turbo-Frame' => 'task-detail-dialog' }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response).not_to be_redirect
        # failed_responses.js renders only a 422 marked as the server's own re-render.
        expect(response.headers['X-Form-Rerendered']).to eq('true')
        expect(response.body).to include('turbo-frame id="task-detail-dialog"')
        expect(Log).to have_received(:warn).with('write action failed', hash_including(method: 'PATCH'))
        expect(task.reload.name).to eq('Revisar PR')
      end
    end

    describe 'DELETE /tasks/:id (Eliminar tarea, frame-scoped)' do
      it 're-renders the delete-dialog frame in place with a non-2xx status instead of redirecting' do
        allow_any_instance_of(Task).to receive(:destroy!)
          .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
        allow(Log).to receive(:warn)

        delete task_path(task), headers: { 'Turbo-Frame' => 'delete-dialog' }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response).not_to be_redirect
        expect(response.body).to include('turbo-frame id="delete-dialog"')
        expect(Log).to have_received(:warn).with('write action failed', hash_including(method: 'DELETE'))
        expect(Task.exists?(task.id)).to be(true)
      end
    end
  end

  # WU4 boards-crud (spec: boards-crud "Rename via Context Menu"). Covers
  # task 4.5 — a lighter-weight, name-only rename distinct from the full
  # Task Detail modal Save (which always sends `column_id` too). Reuses the
  # SAME `PATCH /tasks/:id` endpoint as the modal Save (task 4.6): the
  # payload shape (no `column_id` key at all) is what tells `#update` this
  # is the card's inline rename, not a modal Save, so it must not also try
  # to close the (not open) `task-detail-dialog` frame.
  # WU4 task-reorder-ui (spec: task-reorder, reorder-persistence). Covers
  # tasks 4.1/4.3/4.5/4.6/4.9 — mirrors `spec/requests/columns_spec.rb`'s
  # `PATCH /boards/:board_id/columns/reorder` describe block for the
  # within-column case, and proves the drag-based cross-column `#move`
  # reuses the IDENTICAL `@task.board.columns.find` guard already proven
  # above for the modal move ("PATCH /tasks/:id cross-board move guard").
  describe 'PATCH /columns/:column_id/tasks/reorder (spec: task-reorder, reorder-persistence)' do
    let!(:task_a) { create(:task, column: column, name: 'A', position: 0) }
    let!(:task_b) { create(:task, column: column, name: 'B', position: 1) }
    let!(:task_c) { create(:task, column: column, name: 'C', position: 2) }

    context 'with a full reversed ordered_ids array' do
      it 'renumbers all tasks within the column to the given order and returns 200' do
        reversed_order = [task_c.id, task_b.id, task_a.id]

        patch reorder_column_tasks_path(column), params: { ids: reversed_order }

        expect(response).to have_http_status(:ok)
        expect(reversed_order.map { |id| Task.find(id).position }).to eq([0, 1, 2])
      end
    end

    context 'cross-user and membership-guard failures (spec: reorder-persistence "A failed reorder gives ' \
            'visible user feedback, never silent")' do
      let!(:other_board) { create(:board, name: 'Ajeno') }
      let!(:other_column) { other_board.columns.first }
      let!(:other_task) { create(:task, column: other_column) }

      it "returns 404 for another user's column, without redirecting" do
        patch reorder_column_tasks_path(other_column), params: { ids: [other_task.id] }

        expect(response).to have_http_status(:not_found)
        expect(response).not_to be_redirect
      end

      it 'returns non-2xx for a crafted ids array missing siblings, without redirecting or changing positions' do
        patch reorder_column_tasks_path(column), params: { ids: [task_a.id, task_b.id] } # missing 'C'

        expect(response).not_to be_successful
        expect(response).not_to be_redirect
        expect([task_a, task_b, task_c].map { |t| t.reload.position }).to eq([0, 1, 2])
      end

      it 'returns non-2xx for an ids array containing a foreign task id, without redirecting' do
        patch reorder_column_tasks_path(column), params: { ids: [other_task.id, task_b.id, task_c.id] }

        expect(response).not_to be_successful
        expect(response).not_to be_redirect
      end
    end
  end

  describe 'PATCH /tasks/:id/move (spec: task-reorder "Tasks are drag-movable across columns of the same board")' do
    let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
    let!(:task_x) { create(:task, column: column, name: 'X', position: 0) }
    let!(:task_y) { create(:task, column: column, name: 'Y', position: 1) }
    let!(:task_z) { create(:task, column: in_progress, name: 'Z', position: 0) }

    it 'moves the task to the destination column and renumbers the destination to the given order' do
      patch move_task_path(task_x), params: { column_id: in_progress.id, ids: [task_x.id, task_z.id] }

      expect(response).to have_http_status(:ok)
      task_x.reload
      expect(task_x.column_id).to eq(in_progress.id)
      expect(task_x.position).to eq(0)
      expect(task_z.reload.position).to eq(1)
    end

    # design.md Data Flow: "Source column keeps its now-gapped positions —
    # harmless (UNIQUE holds, append uses max+1)." The source column is
    # NOT renumbered by `#move` (only the destination scope is) — Y simply
    # keeps its pre-move position, leaving a harmless gap where X used to
    # be; the unique `(column_id, position)` index still holds because no
    # two tasks in "To Do" ever collide, and a future append there still
    # resolves via `Positionable`'s `MAX(position) + 1`.
    it 'leaves the source column with a harmless gap instead of renumbering it' do
      patch move_task_path(task_x), params: { column_id: in_progress.id, ids: [task_x.id, task_z.id] }

      expect(task_y.reload.position).to eq(1)
      expect(column.tasks.reload.pluck(:position).uniq.length).to eq(column.tasks.count)
    end

    context 'cross-board rejection (spec: "Cross-board task drag move is rejected identically to the modal ' \
            'guard")' do
      let!(:other_board) { create(:board, user: user, name: 'Otro tablero propio') }
      let!(:foreign_column) { other_board.columns.first }

      it 'returns 404 for a column_id belonging to a DIFFERENT board, via the identical guard proven for the ' \
         'modal move' do
        patch move_task_path(task_x), params: { column_id: foreign_column.id, ids: [task_x.id] }

        expect(response).to have_http_status(:not_found)
        expect(response).not_to be_redirect
      end

      it 'does not move the task — column_id and position remain unchanged' do
        patch move_task_path(task_x), params: { column_id: foreign_column.id, ids: [task_x.id] }

        task_x.reload
        expect(task_x.column_id).to eq(column.id)
        expect(task_x.position).to eq(0)
      end
    end

    describe 'transaction atomicity on a mid-move failure (spec: reorder-persistence "Reorder is atomic across ' \
             'the affected sibling scope")' do
      it 'leaves BOTH the source and target columns fully unchanged when the target renumber fails mid-move' do
        allow_any_instance_of(Task).to receive(:reposition_scope!)
          .and_raise(ActiveRecord::RecordNotFound, 'stub: reorder rejected mid-move')

        patch move_task_path(task_x), params: { column_id: in_progress.id, ids: [task_x.id, task_z.id] }

        expect(response).to have_http_status(:not_found)
        task_x.reload
        expect(task_x.column_id).to eq(column.id) # the column reassignment was rolled back too
        expect(task_x.position).to eq(0)
        expect(task_z.reload.column_id).to eq(in_progress.id)
        expect(task_z.reload.position).to eq(0) # target column left exactly as it was
      end
    end
  end

  # spec: task-reorder "Drag move and modal Column-select move produce
  # consistent results" — proves the two independent move mechanisms
  # (drag-based `#move` and the modal's `#update` Column-select) can be
  # freely interleaved without ever leaving either column in a
  # non-contiguous or duplicate-position state.
  describe 'interleaving drag-move and modal Column-select move (spec: task-reorder)' do
    let!(:in_progress) { board.columns.find_by(name: 'In Progress') }
    let!(:done) { board.columns.find_by(name: 'Done') }
    let!(:task) { create(:task, column: column, name: 'Revisar PR') }

    it 'a task moved via drag is subsequently movable via the modal, leaving both columns contiguous' do
      patch move_task_path(task), params: { column_id: in_progress.id, ids: [task.id] }
      expect(task.reload.column_id).to eq(in_progress.id)

      patch task_path(task),
            params: { task: { name: task.name, description: task.description, column_id: done.id } }

      task.reload
      expect(task.column_id).to eq(done.id)
      expect(in_progress.tasks.reload.map(&:position)).to eq((0...in_progress.tasks.count).to_a)
      expect(done.tasks.reload.map(&:position)).to eq((0...done.tasks.count).to_a)
    end

    it 'a task moved via the modal is subsequently reorderable via drag' do
      other_task = create(:task, column: done, name: 'Ya en Done')

      patch task_path(task),
            params: { task: { name: task.name, description: task.description, column_id: done.id } }
      task.reload
      expect(task.column_id).to eq(done.id)

      patch reorder_column_tasks_path(done), params: { ids: [task.id, other_task.id] }

      expect(response).to have_http_status(:ok)
      expect(task.reload.position).to eq(0)
      expect(other_task.reload.position).to eq(1)
    end
  end

  describe 'PATCH /tasks/:id via context-menu Renombrar (name-only, distinct from the modal Save)' do
    let!(:task) { create(:task, column: column, name: 'Revisar PR', description: 'Ver comentarios') }

    it "updates only the task's name, from the card's inline input" do
      patch task_path(task), params: { task: { name: 'Revisar PR (v2)' } }

      task.reload
      expect(task.name).to eq('Revisar PR (v2)')
      expect(task.description).to eq('Ver comentarios')
      expect(task.column_id).to eq(column.id)
    end

    it 'falls back to "Sin título" when renamed with an empty name' do
      patch task_path(task), params: { task: { name: '' } }

      expect(task.reload.name).to eq('Sin título')
    end

    it 'replaces the task card via turbo_stream, without closing the (not open) task-detail-dialog frame' do
      patch task_path(task), params: { task: { name: 'Revisar PR (v2)' } }

      expect(response.media_type).to eq(Mime[:turbo_stream].to_s)
      expect(response.body).to include('Revisar PR (v2)')
      expect(response.body).not_to include('target="task-detail-dialog"')
    end

    it 'renders the inline-edit-controlled card markup' do
      patch task_path(task), params: { task: { name: 'Revisar PR (v2)' } }

      expect(response.body).to include('data-controller="inline-edit"')
    end

    # The context-menu rename is NOT frame-scoped (no `task-detail-dialog` is
    # open when it's used), unlike the modal Save's frame-scoped write
    # failure test above — no `Turbo-Frame` header is sent here, so this must
    # take `WriteFailureHandling`'s plain `redirect_to` branch, not
    # `render_write_failure_in_frame`'s in-place re-render.
    it 'redirects to the board with an alert and logs when the rename fails at the DB level' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')
      allow(Log).to receive(:warn)

      patch task_path(task), params: { task: { name: 'Revisar PR (v2)' } }

      expect(response).to redirect_to(board_path(column.board))
      expect(response).not_to have_http_status(:unprocessable_content)
      expect(flash[:alert]).to be_present
      expect(Log).to have_received(:warn)
    end
  end
end
