# frozen_string_literal: true

require 'rails_helper'

# notes-sidebar-improvements T6/S6: `SidebarHelper#sorted_notes` orders a
# folder's ALREADY-LOADED notes in memory (Bullet raises on any per-folder
# N+1) according to the CURRENT user's saved `notes_sort` preference.
RSpec.describe SidebarHelper, type: :helper do
  let(:user) { create(:user, :confirmed) }
  let(:folder) { create(:folder, user: user, name: 'Trabajo') }

  before { allow(helper).to receive(:current_user).and_return(user) }

  # Fixed timestamps/positions so every sort value has a distinct,
  # deterministic expected order. "Café"/"café" is the accent/case key:
  # both transliterate+downcase to "cafe", so their relative order comes
  # only from the id tie-break. Direct attribute assignment +
  # `save!(validate: false)` (NOT update_columns — Rails/SkipsModelValidations)
  # still skips the presence validation we don't care about here.
  def titled(title, created_at:, updated_at:, position: 0)
    note = create(:note, folder: folder, title: title)
    note.assign_attributes(created_at: created_at, updated_at: updated_at, position: position)
    note.save!(validate: false)
    note
  end

  let!(:zarza) { titled('Zarza', created_at: 3.days.ago, updated_at: 5.days.ago, position: 5) }
  let!(:angel) { titled('Ángel', created_at: 1.day.ago, updated_at: 6.days.ago, position: 0) }
  let!(:beta)  { titled('beta',  created_at: 2.days.ago, updated_at: 4.days.ago, position: 9) }
  let!(:cafe1) { titled('Café',  created_at: 8.days.ago, updated_at: 8.days.ago) }
  let!(:cafe2) { titled('café',  created_at: 8.days.ago, updated_at: 8.days.ago) }

  expected_orders = {
    # Today's effective order (position asc, id asc) — NOT creation order.
    'created_asc' => %w[Ángel Café café Zarza beta],
    'created_desc' => %w[Ángel beta Zarza café Café],
    # Accent/case-insensitive keys: angel, beta, cafe, cafe, zarza.
    'name_asc' => %w[Ángel beta Café café Zarza],
    'name_desc' => %w[Zarza café Café beta Ángel],
    'updated_desc' => %w[beta Zarza Ángel café Café]
  }.freeze

  it 'sorts each of the five saved orders as documented' do
    expected_orders.each do |value, titles|
      user.update!(notes_sort: value)

      expect(helper.sorted_notes(folder).map(&:title)).to eq(titles), "with #{value}"
    end
  end

  it 'sorts in memory with no queries (the association is already preloaded)' do
    folder.notes.load
    user.notes_sort = 'name_desc'

    queries = 0
    subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') do
      queries += 1
    end

    helper.sorted_notes(folder)

    ActiveSupport::Notifications.unsubscribe(subscriber)
    expect(queries).to be_zero
  end
end
