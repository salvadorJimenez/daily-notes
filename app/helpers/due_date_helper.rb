# frozen_string_literal: true

# The "Fecha límite" of a card (boards-redesign B4, S2). "Today" is the user's
# local day: the layout stores the browser's time zone in the `time_zone`
# cookie, and the app's zone (UTC) is the fallback.
module DueDateHelper
  MONTHS = %w[ene feb mar abr may jun jul ago sep oct nov dic].freeze

  # The "Venció " prefix and the overdue colour are always rendered for a past
  # date; board_view.css turns both off while the card is in a Done column, so
  # a drag into or out of Done is right without a reload.
  def due_date_tag(date)
    today = browser_today
    text = due_date_text(date, today)
    text = safe_join([tag.span('Venció ', class: 'task-card__due-prefix'), text]) if date < today

    tag.time(text, datetime: date.iso8601, class: ['task-card__due', due_date_modifier(date, today)])
  end

  private

  def browser_today
    (ActiveSupport::TimeZone[cookies[:time_zone].to_s] || Time.zone).today
  end

  def due_date_text(date, today)
    return 'Hoy' if date == today
    return 'Mañana' if date == today.tomorrow

    short = "#{date.day} #{MONTHS[date.month - 1]}"
    date.year == today.year ? short : "#{short} #{date.year}"
  end

  def due_date_modifier(date, today)
    return 'task-card__due--overdue' if date < today

    'task-card__due--soon' if date <= today.tomorrow
  end
end
