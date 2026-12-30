# frozen_string_literal: true

# == Schema Information
#
# Table name: notes
#
#  id          :bigint           not null, primary key
#  body        :jsonb            default({"content" => [], "type" => "doc"}), not null
#  font_family :integer          default("sans"), not null
#  position    :integer          default(0), not null
#  body_editor_session :string
#  body_version :integer         default(1), not null
#  title       :string           not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  folder_id   :bigint           not null
#  user_id     :bigint           not null
#
# Indexes
#
#  index_notes_on_folder_id               (folder_id)
#  index_notes_on_folder_id_and_position  (folder_id,position)
#  index_notes_on_user_id                 (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (folder_id => folders.id)
#  fk_rails_...  (user_id => users.id)
#
class Note < ApplicationRecord
  belongs_to :folder
  belongs_to :user

  has_many :blocks, -> { order(:position) }, dependent: :destroy, inverse_of: :note

  enum :font_family, { sans: 0, serif: 1, mono: 2 }

  validates :title, presence: true

  # continuous-editor T1/S7, T2a: the ONE continuous rich-text document stored
  # as Tiptap/ProseMirror JSON. Shape rules live in Notes::Document (see
  # app/models/notes/document.rb); an invalid body makes the whole Note
  # invalid so the controller answers 422 and nothing bad reaches the DB.
  # T2a: only validated when the body CHANGES — a title-only autosave (the
  # common case) skips the document walk and its serialization entirely.
  validates :body, 'notes/document': true, if: :will_save_change_to_body?

  # notes-sidebar-improvements T7/S7 + continuous-editor T7a (S5): matches
  # the term against the title OR against at least one TEXT value inside
  # the note's ONE continuous document (notes.body) OR — until the legacy
  # block discard step runs (T7e, S8) — against the old Block contents as
  # the search works today. The document match is deliberately narrower
  # than the block match: the Tiptap JSON stores node type names
  # ("paragraph", "callout"), attribute values ("info") and mark types
  # ("bold") as ordinary STRING values, so matching every string in the
  # document would find every note by searching "paragraph". The path
  # `strict $.**.text` selects only the members named "text" at any depth
  # (the text nodes' payload — verified against the whole
  # Notes::Document allowlist: no other node, mark or attr carries a
  # "text" member), and `jsonb_typeof(v) = 'string'` keeps only scalar
  # strings so a hand-crafted non-string "text" can never match.
  # `v #>> '{}'` unwraps a scalar jsonb to its text.
  #
  # User-typed wildcards (% _ \) are treated literally via
  # `sanitize_sql_like`, so "a_b" only matches a literal "a_b", not "axb".
  # Scope is chain-scoped: callers pass `current_user.notes.matching(term)`
  # (authorization stays in the caller — see spec/requests/searches_spec.rb).
  scope :matching, lambda { |term|
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(term)}%"

    where(<<~SQL.squish, pattern: pattern).order(Arel.sql('LOWER(notes.title) ASC, notes.id ASC'))
      notes.title ILIKE :pattern
      OR EXISTS (
        SELECT 1
        FROM jsonb_path_query(notes.body, 'strict $.**.text') AS v
        WHERE jsonb_typeof(v) = 'string'
          AND v #>> '{}' ILIKE :pattern
      )
      OR EXISTS (
        SELECT 1
        FROM blocks b, jsonb_path_query(b.content, 'strict $.**') AS v
        WHERE b.note_id = notes.id
          AND jsonb_typeof(v) = 'string'
          AND v #>> '{}' ILIKE :pattern
      )
    SQL
  }

  # Who is writing the body, when an editor is (see Notes::BodyWrite).
  attr_accessor :writing_editor_session

  before_validation :assign_user_from_folder
  before_validation :default_title
  # Every change of the body is a new version, whoever makes it; one made without
  # an editor forgets the last one.
  before_update :new_body_version, if: :will_save_change_to_body?

  private

  def new_body_version
    self.body_version = body_version_in_database + 1
    self.body_editor_session = writing_editor_session
  end

  def assign_user_from_folder
    self.user ||= folder&.user
  end

  # spec: notes-crud "Inline note creation inside a folder" — clicking the
  # folder's "+" icon creates a blank note titled "Sin título" (no separate
  # inline text-input step for notes, unlike folders).
  def default_title
    self.title = 'Sin título' if title.blank?
  end
end
