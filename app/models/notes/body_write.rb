# frozen_string_literal: true

module Notes
  # One save of a note's body (odd/tasks/data-loss-audit.md T6), under the row
  # lock. It is accepted when the body is the stored one, when it is based on the
  # current `body_version`, or when the same editor wrote last: a flush sent
  # while a save is in flight, or a retry after a lost answer, still holds the
  # version it started from. Otherwise somebody else wrote since, and nothing is
  # changed.
  class BodyWrite
    def initialize(note, attributes:, base_version:, editor_session:)
      @note = note
      @attributes = attributes
      @base_version = base_version
      @editor_session = editor_session
    end

    # :saved, :conflict or :invalid (the note then holds the errors).
    def call
      @note.with_lock do
        next :conflict if stale?

        @note.writing_editor_session = @editor_session
        @note.assign_attributes(@attributes)
        @note.save ? :saved : :invalid
      end
    end

    private

    def stale?
      return false if @attributes[:body] == @note.body || @base_version == @note.body_version

      @editor_session.nil? || @editor_session != @note.body_editor_session
    end
  end
end
