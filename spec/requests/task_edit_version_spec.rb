# frozen_string_literal: true

require 'rails_helper'

# odd/tasks/data-loss-audit.md T6: a card dialog opened before the card changed
# elsewhere does not overwrite it (mcp-server specs S7 and S8).
RSpec.describe 'Card edit versions', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user) }
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task) { create(:task, column: todo, name: 'Revisar', description: 'Antes') }
  let!(:label) { create(:label, board: board, name: 'Urgente') }

  let(:token) { 'a' * 16 }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  def fields(**changes)
    { name: 'Revisar', description: 'Antes', column_id: todo.id, due_on: '', label_ids: [''] }.merge(changes)
  end

  def save_dialog(version:, dialog_token: token, **changes)
    patch task_path(task), params: { task: fields(**changes), edit_version: version, dialog_token: dialog_token,
                                     column_was: todo.id }, as: :turbo_stream
  end

  def rename(name)
    patch task_path(task), params: { task: { name: name } }, as: :turbo_stream
  end

  def hidden_version
    response.parsed_body.at_css('input[name="edit_version"]')&.[]('value')
  end

  def expect_conflict
    before = task.reload.attributes
    yield
    expect_conflict_answer
    expect(task.reload.attributes).to eq(before)
  end

  def expect_conflict_answer
    expect(response).to have_http_status(:conflict)
    expect(response.headers['X-Form-Rerendered']).to eq('true')
    expect(response.body).to include('La tarjeta cambió en otro lugar')
  end

  it 'renders the version in the dialog' do
    get task_path(task)

    expect(hidden_version).to eq('1')
  end

  it 'saves a dialog opened on the current version' do
    save_dialog(version: 1, name: 'Nuevo')

    expect(response).to have_http_status(:ok)
    expect(task.reload).to have_attributes(name: 'Nuevo', edit_version: 2)
  end

  it 'refuses a stale dialog, keeping what was typed, and overwrites on saving again' do
    rename('Renombrada en otro lado')

    expect_conflict { save_dialog(version: 1, description: 'Escrito aquí', label_ids: [label.id.to_s]) }
    page = response.parsed_body
    expect(page.at_css('#task_name')['value']).to eq('Revisar')
    expect(page.at_css('#task_description').text.strip).to eq('Escrito aquí')
    expect(page.at_css("input[name='task[label_ids][]'][value='#{label.id}'][checked]")).to be_present
    expect(hidden_version).to eq('2')

    save_dialog(version: hidden_version, description: 'Escrito aquí', label_ids: [label.id.to_s])

    expect(response).to have_http_status(:ok)
    expect(task.reload).to have_attributes(name: 'Revisar', description: 'Escrito aquí', edit_version: 3)
    expect(task.labels).to eq([label])
  end

  it 'refuses again when the card changed once more in between' do
    rename('Uno')
    rename('Dos')

    expect_conflict { save_dialog(version: 2, description: 'x') }
  end

  it 'accepts a stale dialog that would change nothing' do
    task.update!(description: 'Otra')

    save_dialog(version: 1, description: 'Otra')

    expect(response).to have_http_status(:ok)
    expect(task.reload.edit_version).to eq(2)
  end

  it 'accepts the same dialog again after its answer was lost' do
    save_dialog(version: 1, description: 'uno')
    save_dialog(version: 1, description: 'uno dos')

    expect(response).to have_http_status(:ok)
    expect(task.reload.description).to eq('uno dos')
  end

  it 'refuses that dialog once somebody else wrote' do
    save_dialog(version: 1, description: 'uno')
    rename('Otro')

    expect_conflict { save_dialog(version: 1, description: 'uno dos') }
  end

  it 'saves a rename without any version, and reports the step it made' do
    rename('Nuevo')

    expect(response).to have_http_status(:ok)
    expect(response.headers['X-Task-Edit']).to eq("#{task.id} 1 2")
    expect(task.reload).to have_attributes(name: 'Nuevo', edit_version: 2)
  end

  it 'moves and reorders without a new version, and a dialog opened before keeps the new column' do
    patch move_task_path(task), params: { column_id: done.id, ids: [task.id] }
    patch reorder_column_tasks_path(done), params: { ids: [task.id] }
    expect(task.reload.edit_version).to eq(1)

    save_dialog(version: 1, description: 'Tras moverla')

    expect(response).to have_http_status(:ok)
    expect(task.reload).to have_attributes(column_id: done.id, description: 'Tras moverla')
  end

  it 'keeps the version when a label is renamed, recolored or deleted' do
    task.update!(chosen_labels: [label])
    version = task.reload.edit_version

    patch board_label_path(board, label), params: { label: { name: 'Hoy', color: 'blue' } }, as: :turbo_stream
    delete board_label_path(board, label), as: :turbo_stream

    expect(task.reload.edit_version).to eq(version)
  end

  describe 'what counts as a change' do
    let!(:item) { create(:checklist_item, task: task, text: 'Leer') }
    let(:row) { { id: item.id.to_s, text: 'Leer', done: '0', _destroy: '0' } }

    def rows(*list) = { checklist_items_attributes: list }

    def version_after(**changes)
      save_dialog(version: task.reload.edit_version, **rows(row), **changes)
      task.reload.edit_version
    end

    it 'does not count an unchanged dialog' do
      expect(version_after(**rows(row, { text: '' }))).to eq(1)
    end

    it 'counts the name' do
      expect(version_after(name: 'x')).to eq(2)
    end

    it 'counts the description' do
      expect(version_after(description: 'x')).to eq(2)
    end

    it 'counts the due date' do
      expect(version_after(due_on: '2030-01-02')).to eq(2)
    end

    it 'counts the labels' do
      expect(version_after(label_ids: [label.id.to_s])).to eq(2)
    end

    it 'counts a new, checked, renamed or removed checklist item' do
      expect(version_after(**rows(row, { text: 'Probar' }))).to eq(2)
      expect(version_after(**rows(row.merge(done: '1')))).to eq(3)
      expect(version_after(**rows(row.merge(done: '1', text: 'Releer')))).to eq(4)
      expect(version_after(**rows(row.merge(done: '1', text: 'Releer', _destroy: '1')))).to eq(5)
    end
  end
end
