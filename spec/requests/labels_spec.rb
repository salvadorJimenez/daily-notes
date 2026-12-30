# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B5, specs S3 and S15: each board's color labels, managed from
# the task dialog and assigned with the task.
RSpec.describe 'Labels', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:column) { board.columns.find_by(name: 'To Do') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task) { create(:task, column: column, name: 'Revisar PR') }
  let!(:urgent) { create(:label, board: board, name: 'Urgente', color: 'red') }
  let!(:study) { create(:label, board: board, name: 'Estudio', color: 'blue') }
  let(:turbo) { { Accept: 'text/vnd.turbo-stream.html' } }
  let(:frame) do
    { 'Turbo-Frame' => 'task-detail-dialog',
      Accept: 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' }
  end
  # Another user's board, and another board of the same user.
  let!(:stranger_label) { create(:label, name: 'Ajena') }
  let!(:other_board) { create(:board, user: user, name: 'Casa') }
  let!(:other_label) { create(:label, board: other_board, name: 'Casa') }

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  def stored_labels = Label.order(:id).pluck(:id, :board_id, :name, :color)
  def assignments = TaskLabel.order(:task_id, :label_id).pluck(:task_id, :label_id)

  # The turbo_stream elements of the response, as [action, target].
  def streams
    Nokogiri::HTML5.fragment(response.body).css('turbo-stream').map { |el| [el['action'], el['target']] }
  end

  def stream(target)
    Nokogiri::HTML5.fragment(response.body).at_css("turbo-stream[target='#{target}'] template").inner_html
  end

  def pills(node) = node.css('.task-card__labels .label-pill').map { |pill| [pill.text, pill['class']] }

  describe 'POST /boards/:board_id/labels' do
    def create_label(name, color = 'green', on: board)
      post board_labels_path(on), params: { label: { name: name, color: color } }, headers: turbo
    end

    it "creates the label and adds it to the dialog's options and editor" do
      expect { create_label('  Idea ', 'violet') }.to change(board.labels, :count).by(1)

      label = board.labels.reorder(:id).last
      expect(label).to have_attributes(name: 'Idea', color: 'violet', user_id: user.id)
      expect(response).to have_http_status(:ok)
      expect(streams).to eq([%w[append task-label-options], %w[append task-label-editor-list]])
      expect(stream('task-label-options')).to include(%(id="label-option-#{label.id}"), 'label-pill--violet', 'Idea')
      expect(stream('task-label-options')).not_to include('checked')
      expect(stream('task-label-editor-list')).to include(%(id="label-editor-#{label.id}"))
    end

    {
      ['', 'green'] => 'Escribe un nombre para la etiqueta.',
      ['   ', 'green'] => 'Escribe un nombre para la etiqueta.',
      ['a' * 31, 'green'] => 'El nombre admite hasta 30 caracteres.',
      %w[urgente green] => 'Ya hay una etiqueta con ese nombre en este tablero.',
      %w[Idea pink] => 'Elige uno de los colores disponibles.'
    }.each do |(name, color), message|
      it "rejects #{name.inspect} in #{color.inspect} and stores nothing" do
        expect { create_label(name, color) }.not_to(change { stored_labels })

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to eq(message)
      end
    end

    it "answers 404 for another user's board and stores nothing" do
      expect { create_label('Idea', on: stranger_label.board) }.not_to(change { stored_labels })

      expect(response).to have_http_status(:not_found)
    end

    it 'answers a write failure with 422 instead of redirecting' do
      allow_any_instance_of(Label).to receive(:save)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')

      expect { create_label('Idea') }.not_to(change { stored_labels })

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'answers a concurrent duplicate name with the duplicate message' do
      allow_any_instance_of(Label).to receive(:save).and_raise(ActiveRecord::RecordNotUnique, 'stub')

      create_label('Idea')

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to eq('Ya hay una etiqueta con ese nombre en este tablero.')
    end

    it 'requires a signed-in user' do
      delete destroy_user_session_path

      expect { create_label('Idea') }.not_to(change { stored_labels })
      expect(response).not_to have_http_status(:ok)
    end
  end

  describe 'PATCH /boards/:board_id/labels/:id' do
    let!(:plain) { create(:task, column: done, name: 'Sin etiquetas') }

    before { task.update!(chosen_labels: [urgent, study]) }

    def rename(label, name, color = 'amber', on: board)
      patch board_label_path(on, label), params: { label: { name: name, color: color } }, headers: turbo
    end

    it 'renames and recolors it, replacing its pill, its editor row and only the cards using it' do
      rename(urgent, ' Ya ')

      expect(urgent.reload).to have_attributes(name: 'Ya', color: 'amber')
      expect(response).to have_http_status(:ok)
      expect(streams).to eq([['replace', "label-option-pill-#{urgent.id}"],
                             ['replace', "label-editor-#{urgent.id}"],
                             ['replace', "task_#{task.id}"]])
      card = Nokogiri::HTML5.fragment(stream("task_#{task.id}"))
      expect(pills(card)).to eq([['Ya', 'label-pill label-pill--amber'], ['Estudio', 'label-pill label-pill--blue']])
    end

    it 'lets it change only the case of its own name' do
      rename(urgent, 'URGENTE', 'red')

      expect(urgent.reload.name).to eq('URGENTE')
    end

    it 'keeps every card that uses it, without loading the cards one by one' do
      create(:task, column: done, name: 'Otra', chosen_labels: [urgent])

      rename(urgent, 'Ya')

      expect(streams.count { |action, target| action == 'replace' && target.start_with?('task_') }).to eq(2)
    end

    {
      ['', 'red'] => 'Escribe un nombre para la etiqueta.',
      ['a' * 31, 'red'] => 'El nombre admite hasta 30 caracteres.',
      %w[ESTUDIO red] => 'Ya hay una etiqueta con ese nombre en este tablero.',
      %w[Ya pink] => 'Elige uno de los colores disponibles.'
    }.each do |(name, color), message|
      it "rejects #{name.inspect} in #{color.inspect} and changes nothing" do
        expect { rename(urgent, name, color) }.not_to(change { stored_labels })

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to eq(message)
      end
    end

    it "answers 404 for another user's label, another board's one or a foreign board" do
      [[stranger_label, board], [stranger_label, stranger_label.board], [other_label, board],
       [urgent, other_board]].each do |label, on|
        expect { rename(label, 'Robada', on: on) }.not_to(change { stored_labels })
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe 'GET /boards/:board_id/labels/:id/confirm_delete' do
    {
      0 => 'No la usa ninguna tarjeta. No se puede deshacer.',
      1 => 'La usa 1 tarjeta. Se quitará de ella; la tarjeta no se elimina. No se puede deshacer.',
      2 => 'La usan 2 tarjetas. Se quitará de ellas; las tarjetas no se eliminan. No se puede deshacer.'
    }.each do |count, copy|
      it "says how many cards use it (#{count})" do
        create_list(:task, count, column: column, chosen_labels: [urgent])

        get confirm_delete_board_label_path(board, urgent)

        dialog = response.parsed_body.at_css('turbo-frame#delete-dialog')
        expect(dialog.at_css('.delete-dialog__title').text).to eq('¿Eliminar "Urgente"?')
        expect(dialog.at_css('.delete-dialog__body').text).to eq(copy)
        expect(dialog.at_css('form')['action']).to eq(board_label_path(board, urgent))
      end
    end

    it "answers 404 for another user's or another board's label" do
      [[stranger_label, board], [stranger_label, stranger_label.board], [other_label, board]].each do |label, on|
        get confirm_delete_board_label_path(on, label)

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include(label.name == 'Ajena' ? 'Ajena' : 'delete-dialog')
      end
    end
  end

  describe 'DELETE /boards/:board_id/labels/:id' do
    before { task.update!(chosen_labels: [urgent, study]) }

    def destroy_label(label, on: board, headers: turbo)
      delete board_label_path(on, label), headers: headers
    end

    it 'deletes it, removes it from its cards and keeps the cards' do
      expect { destroy_label(urgent) }.not_to change(Task, :count)

      expect(Label.exists?(urgent.id)).to be(false)
      expect(assignments).to eq([[task.id, study.id]])
      expect(streams).to eq([['remove', "label-option-#{urgent.id}"], ['remove', "label-editor-#{urgent.id}"],
                             ['replace', "task_#{task.id}"], %w[update delete-dialog]])
      card = Nokogiri::HTML5.fragment(stream("task_#{task.id}"))
      expect(pills(card).map(&:first)).to eq(['Estudio'])
    end

    it "answers 404 for another user's or another board's label and keeps everything" do
      [[stranger_label, board], [stranger_label, stranger_label.board], [other_label, board],
       [urgent, other_board]].each do |label, on|
        expect { destroy_label(label, on: on) }.not_to(change { [stored_labels, assignments] })
        expect(response).to have_http_status(:not_found)
      end
    end

    it 'keeps the confirmation open with an error after a write failure' do
      allow_any_instance_of(Label).to receive(:destroy!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')

      expect do
        destroy_label(urgent, headers: { 'Turbo-Frame' => 'delete-dialog' })
      end.not_to(change { [stored_labels, assignments] })

      expect(response).to have_http_status(:unprocessable_content)
      error = response.parsed_body.at_css('.delete-dialog__error')
      expect(error.key?('hidden')).to be(false)
    end
  end

  describe 'assigning labels to a task' do
    def checked(html = response.parsed_body)
      html.css('input[name="task[label_ids][]"][checked]').map { |input| input['value'].to_i }
    end

    def options(html = response.parsed_body)
      html.css('.label-option .label-pill').map(&:text)
    end

    it "offers only the board's labels in the detail dialog, with the assigned ones checked" do
      task.update!(chosen_labels: [study])

      get task_path(task)

      expect(options).to eq(%w[Urgente Estudio])
      expect(checked).to eq([study.id])
      expect(response.body).not_to include('Ajena')
    end

    it "offers the board's labels in the creation dialog, none checked and without the editor" do
      get new_column_task_path(column)

      expect(options).to eq(%w[Urgente Estudio])
      expect(checked).to eq([])
      expect(response.parsed_body.at_css('.task-labels__editor')).to be_nil
    end

    it 'creates a task with its labels and shows them on the new card in a stable order' do
      post column_tasks_path(column),
           params: { task: { name: 'Nueva', column_id: column.id, label_ids: ['', study.id, urgent.id] } },
           headers: frame

      created = column.tasks.reorder(:id).last
      expect(created.shown_labels).to eq([urgent, study])
      card = Nokogiri::HTML5.fragment(stream("column-#{column.id}-tasks"))
      expect(pills(card).map(&:first)).to eq(%w[Urgente Estudio])
    end

    it 'assigns and unassigns with Save' do
      patch task_path(task), params: { task: { column_id: column.id, label_ids: ['', urgent.id] } }, headers: frame

      expect(task.reload.labels).to eq([urgent])
      expect(pills(Nokogiri::HTML5.fragment(stream("task_#{task.id}"))).map(&:first)).to eq(['Urgente'])

      patch task_path(task), params: { task: { column_id: column.id, label_ids: [''] } }, headers: frame

      expect(task.reload.labels).to be_empty
      expect(stream("task_#{task.id}")).not_to include('task-card__labels')
    end

    it 'keeps them on a card rename, a drag to another column and a reorder' do
      task.update!(chosen_labels: [urgent])

      patch task_path(task), params: { task: { name: 'Otro' } }, headers: turbo
      expect(pills(Nokogiri::HTML5.fragment(stream("task_#{task.id}"))).map(&:first)).to eq(['Urgente'])

      patch move_task_path(task), params: { column_id: done.id, ids: [task.id] }
      patch reorder_column_tasks_path(done), params: { ids: [task.id] }

      expect(task.reload).to have_attributes(column_id: done.id, name: 'Otro')
      expect(task.labels).to eq([urgent])
    end

    it 'keeps them when saving the dialog moves the task to another column' do
      task.update!(chosen_labels: [urgent])

      patch task_path(task), params: { task: { column_id: done.id, label_ids: ['', urgent.id] } }, headers: frame

      expect(task.reload.column_id).to eq(done.id)
      expect(task.labels).to eq([urgent])
    end

    it "rejects another user's, another board's or a missing label and changes nothing" do
      task.update!(description: 'Antes', chosen_labels: [study])

      [stranger_label.id, other_label.id, 0, 'x'].each do |id|
        expect do
          patch task_path(task),
                params: { task: { name: 'Robada', description: 'x', column_id: done.id, due_on: '2026-12-22',
                                  label_ids: ['', urgent.id, id] } },
                headers: frame
        end.not_to(change { [task.reload.attributes, assignments] })
        expect(response).to have_http_status(:not_found)
      end
    end

    it 'saves the rest when a listed label was deleted elsewhere' do
      gone = urgent.id
      urgent.destroy!

      patch task_path(task), params: { task: { name: 'Otro', column_id: column.id, label_ids: ['', gone, study.id] } },
                             headers: frame

      expect(response).to have_http_status(:ok)
      expect(task.reload.name).to eq('Otro')
      expect(task.labels).to eq([study])
    end

    it 'creates the task without a label deleted elsewhere' do
      gone = urgent.id
      urgent.destroy!

      post column_tasks_path(column),
           params: { task: { name: 'Nueva', column_id: column.id, label_ids: ['', gone, study.id] } }, headers: frame

      expect(response).to have_http_status(:ok)
      expect(Task.find_by!(name: 'Nueva').labels).to eq([study])
    end

    it 'creates nothing with a foreign label' do
      [stranger_label.id, other_label.id].each do |id|
        expect do
          post column_tasks_path(column),
               params: { task: { name: 'Nueva', column_id: column.id, label_ids: ['', id] } }, headers: frame
        end.not_to(change { [Task.count, assignments] })
        expect(response).to have_http_status(:not_found)
      end
    end

    it 'keeps the chosen boxes checked, and stores nothing, after a failed Save' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')

      expect do
        patch task_path(task), params: { task: { column_id: column.id, label_ids: ['', study.id] } }, headers: frame
      end.not_to(change { assignments })

      expect(response).to have_http_status(:unprocessable_content)
      expect(checked).to eq([study.id])
    end

    it 'keeps the chosen boxes checked after a failed creation' do
      allow_any_instance_of(Task).to receive(:save!)
        .and_raise(ActiveRecord::StatementInvalid, 'stub: connection dropped')

      post column_tasks_path(column),
           params: { task: { name: 'Nueva', column_id: column.id, label_ids: ['', urgent.id] } }, headers: frame

      expect(response).to have_http_status(:unprocessable_content)
      expect(checked).to eq([urgent.id])
    end
  end

  describe 'the board page' do
    it "shows each card's labels, by name, in the order they were created" do
      task.update!(chosen_labels: [study, urgent])
      second = create(:task, column: done, chosen_labels: [study])
      create(:task, column: done, name: 'Sin etiquetas')

      get board_path(board)

      html = response.parsed_body
      expect(pills(html.at_css("#task_#{task.id}")))
        .to eq([['Urgente', 'label-pill label-pill--red'], ['Estudio', 'label-pill label-pill--blue']])
      expect(pills(html.at_css("#task_#{second.id}")).map(&:first)).to eq(['Estudio'])
      expect(html.css('.task-card__labels').size).to eq(2)
    end
  end

  describe 'renaming a column' do
    let(:column_name) { { column: { name: 'Pendiente' } } }

    # The cards are not rendered again (data-loss-audit E3).
    it 'leaves the cards, and so their labels, alone' do
      task.update!(chosen_labels: [urgent])
      create(:task, column: column, chosen_labels: [study])

      patch column_path(column), params: column_name, headers: turbo

      expect(response).to have_http_status(:ok)
      expect(streams).to eq([['replace', "header_column_#{column.id}"], ['replace', "rename_column_#{column.id}"]])
      expect(response.body).not_to include('task-card')
    end

    it 'still works when no card has a label' do
      create(:task, column: column)

      patch column_path(column), params: column_name, headers: turbo

      expect(response).to have_http_status(:ok)
      expect(column.reload.name).to eq('Pendiente')
    end
  end

  describe 'deleting what holds the cards' do
    before { task.update!(chosen_labels: [urgent]) }

    it 'removes the assignments with a task' do
      delete task_path(task), headers: turbo

      expect(assignments).to be_empty
      expect(Label.exists?(urgent.id)).to be(true)
    end

    it 'removes the assignments with a column' do
      create(:task, column: column, chosen_labels: [study])

      delete column_path(column), headers: turbo

      expect(assignments).to be_empty
      expect(board.labels.count).to eq(2)
    end

    it 'removes the labels with a board' do
      create(:task, column: done, chosen_labels: [study, urgent])

      delete board_path(board), headers: turbo

      expect(assignments).to be_empty
      expect(Label.order(:id)).to eq([stranger_label, other_label])
    end
  end
end
