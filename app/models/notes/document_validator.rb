# frozen_string_literal: true

module Notes
  # Bridges the `Notes::Document` PORO into `Note`'s validations
  # (continuous-editor T1/S7): `validates :body, 'notes/document': true`. Every
  # document error is forwarded onto the `body` attribute, so the
  # controller's 422 reports the real reason and nothing invalid is ever
  # saved. Kept as its own class (not a lambda in Note) to mirror the
  # app's PORO/validator discipline (Blocks::Content, Theming::Preference).
  class DocumentValidator < ActiveModel::EachValidator
    def validate_each(record, attribute, value)
      document = Document.new(value)
      return if document.valid?

      document.errors.each do |error|
        record.errors.add(attribute, error.message)
      end
    end
  end
end
