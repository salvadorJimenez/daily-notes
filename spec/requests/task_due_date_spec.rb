# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B4, spec S2 ("cards gain Fecha límite, shown on the card,
# highlighted when overdue"). "Today" is the browser's local day, sent in the
# `time_zone` cookie.
RSpec.describe 'Task due date', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') }
  let!(:column) { board.columns.find_by(name: 'To Do') }
  let!(:done) { board.columns.find_by(name: 'Done') }
  let(:frame) do
    { 'Turbo-Frame' => 'task-detail-dialog',
      Accept: 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' }
  end
  let(:invalid_dates) { ['2026-02-30', '2026-13-01', '22/12/2026', 'mañana', '0000-01-01'] }

  before do
    travel_to Time.utc(2026, 12, 20, 12, 0)
    post user_session_path, params: { user: { email: user.email, password: password } }
  end

  def due_on(value) = create(:task, column: column, name: 'Revisar PR', due_on: value)

  def card_due(task, html = response.parsed_body)
    html.at_css("#task_#{task.id} .task-card__due")
  end

  def label(task)
    get board_path(board)
    card_due(task)&.text&.squish
  end

  # The card inside a turbo_stream template.
  def stream_due
    Nokogiri::HTML5.fragment(response.body).at_css('.task-card__due')&.text&.squish
  end

  describe 'saving it' do
    it 'sets the date from the creation dialog and shows it on the new card' do
      post column_tasks_path(column),
           params: { task: { name: 'Nueva', column_id: column.id, due_on: '2026-12-22' } }, headers: frame

      expect(response).to have_http_status(:ok)
      expect(column.tasks.reload.map(&:due_on)).to eq([Date.new(2026, 12, 22)])
      expect(stream_due).to eq('22 dic')
    end

    %w[2026-02-30 mañana].each do |value|
      it "creates nothing from the creation dialog with #{value.inspect}" do
        expect do
          post column_tasks_path(column),
               params: { task: { name: 'Nueva', description: 'Sigue', column_id: column.id, due_on: value } },
               headers: frame
        end.not_to change(Task, :count)

        expect(response).to have_http_status(:unprocessable_content)
        page = response.parsed_body
        expect(page.at_css('input[name="task[name]"]')['value']).to eq('Nueva')
        expect(page.at_css('.task-detail-dialog__error')['hidden']).to be_nil
      end
    end

    it 'sets, changes and clears the date from the detail dialog' do
      task = due_on(nil)

      ['2026-12-22', '2027-01-05', ''].each do |value|
        patch task_path(task), params: { task: { name: task.name, column_id: column.id, due_on: value } },
                               headers: frame

        expect(response).to have_http_status(:ok)
        expect(task.reload.due_on).to eq(value.presence && Date.iso8601(value))
      end
      expect(stream_due).to be_nil
    end

    it 'leaves the stored task unchanged and keeps the stored date in the form for an invalid date' do
      task = due_on('2026-12-22')

      invalid_dates.each do |value|
        patch task_path(task),
              params: { task: { name: 'Otro', column_id: done.id, due_on: value } }, headers: frame

        expect(response).to have_http_status(:unprocessable_content), value
        expect(response.parsed_body.at_css('input[name="task[due_on]"]')['value']).to eq('2026-12-22')
        expect(task.reload).to have_attributes(name: 'Revisar PR', column_id: column.id,
                                               due_on: Date.new(2026, 12, 22))
      end
    end

    it 'redirects with an alert, changing nothing, for an invalid date outside the dialog frame' do
      task = due_on('2026-12-22')

      patch task_path(task), params: { task: { name: 'Otro', due_on: '2026-02-30' } }

      expect(response).to redirect_to(board_path(board))
      expect(flash[:alert]).to be_present
      expect(task.reload).to have_attributes(name: 'Revisar PR', due_on: Date.new(2026, 12, 22))
    end

    it 'keeps the date through a card rename, a move from the dialog and a drag move' do
      task = due_on('2026-12-22')

      patch task_path(task), params: { task: { name: 'Renombrada' } }
      expect(stream_due).to eq('22 dic')
      patch task_path(task), params: { task: { name: task.name, column_id: done.id } }
      patch move_task_path(task), params: { column_id: column.id, ids: [task.id] }

      expect(task.reload).to have_attributes(column_id: column.id, due_on: Date.new(2026, 12, 22))
    end
  end

  describe 'the dialogs' do
    it 'prefills "Fecha límite" in the detail dialog' do
      get task_path(due_on('2026-12-22'))

      page = response.parsed_body
      input = page.at_css('input[type="date"][name="task[due_on]"]')
      expect(input['value']).to eq('2026-12-22')
      expect(page.at_css("label[for='#{input['id']}']").text).to eq('Fecha límite')
    end

    it 'offers an empty "Fecha límite" in the creation dialog' do
      get new_column_task_path(column)

      input = response.parsed_body.at_css('input[type="date"][name="task[due_on]"]')
      expect(input['value']).to be_blank
    end
  end

  describe 'the card label (today: 20 dic 2026)' do
    {
      '2026-12-20' => 'Hoy',
      '2026-12-21' => 'Mañana',
      '2026-12-22' => '22 dic',
      '2027-12-22' => '22 dic 2027',
      '2026-12-19' => 'Venció 19 dic',
      '2025-01-31' => 'Venció 31 ene 2025'
    }.each do |date, text|
      it "reads #{text.inspect} for #{date}" do
        expect(label(due_on(date))).to eq(text)
      end
    end

    it 'marks only past dates as overdue and keeps the ISO date on the element' do
      late = due_on('2026-12-15')
      today = due_on('2026-12-20')

      get board_path(board)

      expect(card_due(late)['class']).to include('task-card__due--overdue')
      expect(card_due(late)['datetime']).to eq('2026-12-15')
      expect(card_due(today)['class']).to include('task-card__due--soon')
      expect(card_due(today)['class']).not_to include('overdue')
    end

    it 'shows nothing on a card without a date' do
      expect(label(due_on(nil))).to be_nil
    end

    it 'calls the first of January "Mañana" on New Year\'s Eve' do
      travel_to Time.utc(2026, 12, 31, 12, 0)

      expect(label(due_on('2027-01-01'))).to eq('Mañana')
    end
  end

  describe "today is the browser's local day" do
    let!(:task) { due_on('2026-12-22') }

    it 'is still "Hoy" at UTC-6 when UTC has moved to the next day' do
      cookies['time_zone'] = 'America/Mexico_City'
      travel_to Time.utc(2026, 12, 23, 5, 59)
      expect(label(task)).to eq('Hoy')

      travel_to Time.utc(2026, 12, 23, 6, 0)
      expect(label(task)).to eq('Venció 22 dic')
    end

    it 'is already past east of UTC while UTC is still on the day' do
      cookies['time_zone'] = 'Pacific/Kiritimati'
      travel_to Time.utc(2026, 12, 22, 12, 0)

      expect(label(task)).to eq('Venció 22 dic')
    end

    [nil, '', 'No/Such_Zone', '../../etc/passwd'].each do |zone|
      it "falls back to UTC with the cookie #{zone.inspect}" do
        cookies['time_zone'] = zone if zone
        travel_to Time.utc(2026, 12, 23, 3, 0)

        expect(label(task)).to eq('Venció 22 dic')
        expect(response).to have_http_status(:ok)
      end
    end

    it 'applies to the card a save sends back' do
      cookies['time_zone'] = 'America/Mexico_City'
      travel_to Time.utc(2026, 12, 23, 3, 0)

      patch task_path(task), params: { task: { name: task.name, column_id: column.id, due_on: '2026-12-22' } },
                             headers: frame

      expect(stream_due).to eq('Hoy')
    end
  end
end
