# frozen_string_literal: true

# Thin wrapper over Rails.logger so call sites write
# `Log.info("note created", note_id: note.id)` instead of hand-rolling a
# string every time. Structured context (the keyword args) rides through as
# a Hash to whatever `config.log_formatter` is set — `JsonLogFormatter` in
# production turns it into top-level JSON keys Datadog can facet on;
# development's default formatter just inspects the Hash.
module Log
  class << self
    def debug(message, **context) = write(:debug, message, context)
    def info(message, **context) = write(:info, message, context)
    def warn(message, **context) = write(:warn, message, context)

    def error(message, exception: nil, **context)
      context = context.merge(error: exception.class.name, error_message: exception.message) if exception
      write(:error, message, context)
    end

    private

    def write(level, message, context)
      Rails.logger.public_send(level) { context.empty? ? message : { message: message }.merge(context) }
    end
  end
end
