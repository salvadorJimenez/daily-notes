# frozen_string_literal: true

# One JSON object per log line, matching Datadog's log-parsing defaults
# (`timestamp`, `level`, `message` are auto-recognized facets — no custom
# pipeline needed on the Datadog side). Any Hash passed as the log message
# (see `Log`) is merged in as top-level attributes, so structured context
# becomes searchable/faceted in Datadog instead of buried in free text.
class JsonLogFormatter < Logger::Formatter
  def call(severity, time, _progname, msg)
    entry = {
      timestamp: time.utc.iso8601(3),
      level: severity,
      service: Rails.application.class.module_parent_name.underscore
    }
    entry.merge!(msg.is_a?(Hash) ? msg : { message: msg2str(msg) })
    "#{entry.to_json}\n"
  end
end
