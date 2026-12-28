# frozen_string_literal: true

# Color labels (boards-redesign B5). A pill always shows the label's name; its
# color is a class, so it survives the lifted drag preview, which strips the
# data attributes.
module LabelsHelper
  COLOR_NAMES = {
    'red' => 'Rojo', 'amber' => 'Ámbar', 'green' => 'Verde',
    'blue' => 'Azul', 'violet' => 'Violeta', 'gray' => 'Gris'
  }.freeze

  def label_pill(label, **)
    tag.span(label.name, class: "label-pill label-pill--#{label.color}", **)
  end

  def label_color_options(selected = 'blue')
    options_for_select(Label::COLORS.map { |color| [COLOR_NAMES.fetch(color), color] }, selected)
  end
end
