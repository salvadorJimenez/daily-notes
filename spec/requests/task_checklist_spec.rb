# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B6, spec S4 ("cards gain Checklist, subtasks with progress")
# and S7 (both views): items are saved with the task from its dialogs.
RSpec.describe 'Task checklist', type: :request do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:column) { board.columns.find_by(name: 'To Do') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let!(:task) { create(:task, column: column, name: 'Revisar PR') }
  let!(:intro) { create(:checklist_item, task: task, text: 'Leer la intro', done: true) }
  let!(:setup) { create(:checklist_item, task: task, text: 'Instalar') }
  # An item of another task of the same user, and one of another user.
  let!(:sibling_item) { create(:checklist_item, task: create(:task, column: column), text: 'Vecino') }
  let!(:stranger_item) { create(:checklist_item, text: 'Ajeno') }
  let(:turbo) { { Accept: 'text/vnd.turbo-stream.html' } }
  let(:frame) do
    { 'Turbo-Frame' => 'task-detail-dialog',
      Accept: 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' }
  end

  before { post user_session_path, params: { user: { email: user.email, password: password } } }

  def stored = ChecklistItem.order(:id).pluck(:id, :task_id, :text, :done)

  def rows(*items) = items.each_with_index.to_h { |item, i| [i.to_s, item] }

  def save(items, on: task, **attributes)
    patch task_path(on),
          params: { task: { name: on.name, column_id: on.column_id, checklist_items_attributes: items, **attributes } },
          headers: frame
  end

  def create_task(items)
    post column_tasks_path(column),
         params: { task: { name: 'Nueva', column_id: column.id, checklist_items_attributes: items } },
         headers: frame
  end

  # The progress shown by a card, in the page or inside a turbo_stream.
  def progress(node) = node.at_css('.task-card__checklist-count')&.text

  def stream_card = Nokogiri::HTML5.fragment(response.body.gsub(%r{</?template>}, ''))

  def card(record) = response.parsed_body.at_css("#task_#{record.id}")

  def dialog_rows
    response.parsed_body.css('.checklist__items .checklist__item').map do |row|
      [row.at_css('.checklist__text')['value'], !row.at_css('.checklist__check')['checked'].nil?]
    end
  end

  describe 'the dialogs' do
    it 'lists the stored items in order, with the count' do
      get task_path(task), headers: frame

      expect(dialog_rows).to eq([['Leer la intro', true], ['Instalar', false]])
      expect(response.parsed_body.at_css('.checklist__count').text).to eq('1/2')
      expect(response.parsed_body.at_css('.checklist__new')['maxlength']).to eq('200')
    end

    it 'starts empty in the creation dialog' do
      get new_column_task_path(column), headers: frame

      expect(dialog_rows).to be_empty
      expect(response.parsed_body.at_css('.checklist__count')['hidden']).not_to be_nil
      expect(response.parsed_body.at_css('.checklist__new')).to be_present
    end
  end

  describe 'saving' do
    it 'creates the items with the task, ignoring blank ones' do
      create_task(rows({ text: 'Uno', done: '0' }, { text: '  ', done: '0' }, { text: 'Dos', done: '1' }))

      expect(response).to have_http_status(:ok)
      created = column.tasks.reorder(:id).last
      expect(created.checklist_items.map { |i| [i.text, i.done, i.user_id] })
        .to eq([['Uno', false, user.id], ['Dos', true, user.id]])
      expect(progress(stream_card)).to eq('1/2')
    end

    it 'adds, checks, renames and removes from the detail dialog' do
      save(rows({ id: intro.id, _destroy: '1' }, { id: setup.id, text: 'Instalar todo', done: '1' },
                { text: 'Probar', done: '0' }))

      expect(response).to have_http_status(:ok)
      expect(task.checklist_items.reload.map { |i| [i.text, i.done] })
        .to eq([['Instalar todo', true], ['Probar', false]])
      expect(progress(stream_card)).to eq('1/2')
    end

    it 'shows no progress once the last item is removed' do
      save(rows({ id: intro.id, _destroy: '1' }, { id: setup.id, _destroy: '1' }))

      expect(task.checklist_items.reload).to be_empty
      expect(stream_card.at_css('.task-card__checklist')).to be_nil
    end

    it 'leaves the items alone when the request has none (card rename)' do
      expect { patch task_path(task), params: { task: { name: 'Otro' } }, headers: turbo }
        .not_to(change { stored })

      expect(progress(stream_card)).to eq('1/2')
    end

    it 'keeps them when the task moves' do
      expect { patch move_task_path(task), params: { column_id: done.id, ids: [task.id] } }
        .not_to(change { stored })
      expect { save({}, column_id: column.id) }.not_to(change { stored })
    end
  end

  describe 'a rejected save' do
    def expect_unchanged(status, &)
      expect(&).not_to(change { [stored, Task.order(:id).pluck(:id, :name, :column_id)] })
      expect(response).to have_http_status(status)
    end

    it 'keeps everything when a text is too long, showing what was typed' do
      expect_unchanged(:unprocessable_content) do
        save(rows({ id: setup.id, done: '1' }, { id: intro.id, _destroy: '1' }, { text: 'a' * 201 }), name: 'Otro')
      end

      expect(dialog_rows).to eq([['Leer la intro', true], ['Instalar', true], ['a' * 201, false]])
      removed = response.parsed_body.at_css(".checklist__item[data-item-id='#{intro.id}']")
      expect(removed['hidden']).not_to be_nil
      expect(removed.at_css('[data-checklist-destroy]')['value']).to eq('1')
    end

    it 'keeps everything when there would be too many items' do
      expect_unchanged(:unprocessable_content) do
        save(rows(*Array.new(49) { |i| { text: "n#{i}" } }), name: 'Otro')
      end
    end

    it 'creates nothing with an invalid item' do
      expect_unchanged(:unprocessable_content) { create_task(rows({ text: 'a' * 201 })) }

      expect(dialog_rows).to eq([['a' * 201, false]])
    end

    %i[sibling_item stranger_item].each do |name|
      it "cannot change or remove the #{name}" do
        item = send(name)

        expect_unchanged(:not_found) { save(rows({ id: item.id, text: 'Robado' }), name: 'Otro') }
        expect_unchanged(:not_found) { save(rows({ id: item.id, _destroy: '1' })) }
        expect_unchanged(:not_found) { create_task(rows({ id: item.id, text: 'Robado' })) }
      end
    end

    it 'saves the rest when a listed item was deleted elsewhere' do
      gone = intro.id
      intro.destroy!

      save(rows({ id: gone, text: 'Leer la intro', done: '1' }, { id: setup.id, text: 'Instalar todo' },
                { text: 'Nuevo' }), name: 'Otro')

      expect(response).to have_http_status(:ok)
      expect(task.reload.name).to eq('Otro')
      expect(task.checklist_items.pluck(:text)).to eq(['Instalar todo', 'Nuevo'])
    end

    it 'saves the rest when an item to remove was already deleted elsewhere' do
      gone = intro.id
      intro.destroy!

      save(rows({ id: gone, _destroy: '1' }, { id: setup.id, _destroy: '1' }), name: 'Otro')

      expect(response).to have_http_status(:ok)
      expect(task.reload.name).to eq('Otro')
      expect(task.checklist_items).to be_empty
    end

    it 'creates the task without an item deleted elsewhere' do
      gone = intro.id
      intro.destroy!

      create_task(rows({ id: gone, text: 'Leer la intro' }, { text: 'Nuevo' }))

      expect(response).to have_http_status(:ok)
      expect(Task.find_by!(name: 'Nueva').checklist_items.pluck(:text)).to eq(['Nuevo'])
    end

    it "changes nothing when another user's item comes with a deleted one" do
      gone = intro.id
      intro.destroy!

      expect_unchanged(:not_found) do
        save(rows({ id: gone, text: 'x' }, { id: stranger_item.id, text: 'Robado' }), name: 'Otro')
      end
    end

    it "cannot reach another user's task" do
      other = stranger_item.task

      expect_unchanged(:not_found) do
        patch task_path(other), params: { task: { name: 'x', checklist_items_attributes: rows({ text: 'y' }) } },
                                headers: frame
      end
    end
  end

  describe 'the board' do
    let!(:plain) { create(:task, column: column, name: 'Sin lista') }
    let!(:complete) { create(:task, column: done, name: 'Lista') }

    before { create(:checklist_item, task: complete, text: 'Hecho', done: true) }

    it 'shows n/m and a bar on cards with items, highlighting a complete one' do
      get board_path(board)

      expect(progress(card(task))).to eq('1/2')
      expect(card(task).at_css('.task-card__progress-fill')['style']).to eq('width: 50%')
      expect(card(task).at_css('.task-card__checklist')['class']).not_to include('--complete')
      expect(progress(card(complete))).to eq('1/1')
      expect(card(complete).at_css('.task-card__checklist')['class']).to include('task-card__checklist--complete')
      expect(card(plain).at_css('.task-card__checklist, .task-card__progress')).to be_nil
    end

    it 'renders a renamed column and a recolored label with the progress of every card' do
      label = create(:label, board: board)
      task.update!(chosen_labels: [label])
      plain.update!(chosen_labels: [label])

      patch column_path(column), params: { column: { name: 'Otra' } }, headers: turbo
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('1/2')

      patch board_label_path(board, label), params: { label: { name: 'Ya', color: 'red' } }, headers: turbo
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('1/2')
    end

    it 'removes the items with the task, the column or the board' do
      expect { delete task_path(complete), headers: turbo }.to change(ChecklistItem, :count).by(-1)
      expect { delete column_path(column), headers: turbo }.to change(ChecklistItem, :count).by(-3)

      create(:checklist_item, task: create(:task, column: done), text: 'Último')
      expect { delete board_path(board), headers: turbo }.to change(ChecklistItem, :count).by(-1)
    end
  end
end
