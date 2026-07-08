# frozen_string_literal: true

class Block < ApplicationRecord
  belongs_to :note
  belongs_to :user

  # `scopes: false` avoids generating a `Block.table` class-level scope,
  # which would otherwise collide with `ActiveRecord::Relation#table`.
  enum :block_type, { paragraph: 0, heading: 1, checklist: 2, bulleted_list: 3, table: 4 }, scopes: false

  validates :position, uniqueness: { scope: :note_id }
  validate :merge_content_shape_errors, if: -> { block_type.present? }

  before_validation :assign_user_from_note
  before_validation :assign_next_position

  private

  def assign_user_from_note
    self.user ||= note&.user
  end

  # Delegates `content` JSONB shape validation to the per-type
  # `Blocks::Content::*` PORO and folds its errors into `self`.
  def merge_content_shape_errors
    content_validation = Blocks::Content.for(self)
    return if content_validation.valid?

    errors.merge!(content_validation.errors)
  end

  def assign_next_position
    return if position.present?

    self.position = next_position_for_note
  end

  def next_position_for_note
    return 0 unless note

    (note.blocks.maximum(:position) || -1) + 1
  end
end
