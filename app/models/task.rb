# frozen_string_literal: true

# == Schema Information
#
# Table name: tasks
#
#  id          :bigint           not null, primary key
#  description :text
#  due_on      :date
#  name        :string           not null
#  position    :integer          not null
#  edit_token  :string
#  edit_version :integer         default(1), not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  board_id    :bigint           not null
#  column_id   :bigint           not null
#  user_id     :bigint           not null
#
# Indexes
#
#  index_tasks_on_board_id                (board_id)
#  index_tasks_on_column_id               (column_id)
#  index_tasks_on_column_id_and_position  (column_id,position) UNIQUE
#  index_tasks_on_user_id                 (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (board_id => boards.id)
#  fk_rails_...  (column_id => columns.id)
#  fk_rails_...  (user_id => users.id)
#
# No `status`/`done`/`completed` field by design (spec: boards-data-model
# "Task completion is column-based, not a status field") — completion is a
# user-defined convention derived from which Column a Task currently
# belongs to, not a schema-enforced boolean or enum.
class Task < ApplicationRecord
  include Positionable

  CHECKLIST_MAX_ITEMS = 50

  belongs_to :column
  belongs_to :board
  belongs_to :user

  has_many :task_labels, dependent: :delete_all, inverse_of: :task
  has_many :labels, through: :task_labels

  # The checklist (boards-redesign B6), saved with the task by its dialogs. An
  # id of another task's item raises `ActiveRecord::RecordNotFound`.
  has_many :checklist_items, -> { order(:id) }, dependent: :delete_all, inverse_of: :task
  accepts_nested_attributes_for :checklist_items, allow_destroy: true

  # The labels picked in a task dialog (nil: leave them as they are). Assigning
  # `labels=` on a stored task writes at once, so they are written by the save
  # itself, in its transaction.
  attr_accessor :chosen_labels

  # Which dialog is writing, when one is (see #stale_edit?).
  attr_accessor :writing_edit_token

  # The card's pills, in creation order so none moves when a label is renamed.
  # Pages listing many cards preload `task_labels: :label` (not `:labels`,
  # which Bullet reports as unused when no card has one); a single card reads
  # `labels` in one query.
  def shown_labels
    (task_labels.loaded? ? task_labels.map(&:label) : labels.to_a).sort_by(&:id)
  end

  # [done, total] of the checklist, or nil without one. Pages listing many cards
  # preload `checklist_items`.
  def checklist_progress
    items = checklist_items.to_a
    [items.count(&:done?), items.size] if items.any?
  end

  positioned_within :column

  ISO_DATE = /\A\d{4}-\d{2}-\d{2}\z/

  validates :name, presence: true
  validate :due_on_must_be_a_date
  validate :checklist_within_limit

  before_validation :assign_board_and_user_from_column
  before_validation :default_name
  before_validation :drop_blank_checklist_items
  # A new version for every change of what a card dialog would overwrite. Not
  # for the column: a dialog only sends a column the user chose.
  before_update :new_edit_version, if: :content_changed?
  after_save -> { self.labels = chosen_labels }, if: :chosen_labels

  # Whether the changes assigned to a card shown at `version` would overwrite
  # ones made since (odd/tasks/data-loss-audit.md T6). No version: a rename,
  # which only writes the name. The dialog that wrote last may send again, as
  # after a lost answer.
  def stale_edit?(version)
    return false if version.blank? || version.to_s == edit_version.to_s
    return false if writing_edit_token && writing_edit_token == edit_token

    content_changed?
  end

  private

  def new_edit_version
    self.edit_version = edit_version_in_database + 1
    self.edit_token = writing_edit_token
  end

  def content_changed?
    will_save_change_to_name? || will_save_change_to_due_on? || description_changed_beyond_line_endings? ||
      labels_changed? || checklist_changed?
  end

  # A form sends CRLF, and "" for no description.
  def description_changed_beyond_line_endings?
    description.to_s.gsub("\r\n", "\n") != description_in_database.to_s.gsub("\r\n", "\n")
  end

  def labels_changed?
    !chosen_labels.nil? && chosen_labels.map(&:id).sort != label_ids.sort
  end

  # Looks only at the items assigned in memory. The dialog's empty "new item"
  # field is not one.
  def checklist_changed?
    checklist_items.target.any? do |item|
      next item.text.present? && !item.marked_for_destruction? if item.new_record?

      item.marked_for_destruction? || item.text.blank? || item.changed?
    end
  end

  # A blank item is not an item: a new one is not stored and an emptied one is
  # removed. Looks only at the items assigned in memory.
  def drop_blank_checklist_items
    checklist_items.target.each { |item| item.mark_for_destruction if item.text.blank? }
  end

  # Only an addition can exceed the limit, so other saves do not load the items.
  def checklist_within_limit
    return unless checklist_items.target.any?(&:new_record?)
    return if checklist_items.reject(&:marked_for_destruction?).size <= CHECKLIST_MAX_ITEMS

    errors.add(:checklist_items, "admite hasta #{CHECKLIST_MAX_ITEMS} elementos")
  end

  # boards-redesign B4 (S2): the date is optional, but a value that is not one
  # must be rejected. Left to the type cast it would become nil and silently
  # clear the stored date (or be read loosely, like "2026-12-22x").
  def due_on_must_be_a_date
    given = due_on_before_type_cast
    return if given.blank?
    return if due_on&.year&.positive? && (!given.is_a?(String) || given.match?(ISO_DATE))

    errors.add(:due_on, :invalid)
  end

  # spec: boards-data-model "Denormalized board and user scoping on Task" —
  # both are write-once, derived from the owning Column, so authz checks
  # (and the cross-board move guard in a later WU) can scope directly
  # without traversing column -> board -> user.
  def assign_board_and_user_from_column
    self.board ||= column&.board
    self.user ||= column&.user
  end

  def default_name
    self.name = 'Sin título' if name.blank?
  end
end
