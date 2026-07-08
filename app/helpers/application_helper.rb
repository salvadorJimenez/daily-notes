# frozen_string_literal: true

module ApplicationHelper
  # Renders a Lucide-style inline SVG partial from app/views/icons/_<name>.html.erb.
  # Inline (not <img>/<use>) so `stroke`/`fill: currentColor` inherit the
  # --color-* theme tokens instead of being baked into a static asset.
  #
  # icon("mail", class: "w-4 h-4") => "<svg class=\"w-4 h-4\" ...>...</svg>"
  # icon("does-not-exist")         => raises ActionView::MissingTemplate
  def icon(name, **opts)
    css_class = opts.delete(:class)

    render "icons/#{name}", **opts, css_class: css_class
  end
end
