# frozen_string_literal: true

module ColumnHelper
  # boards-redesign B3: the color of the header's bottom rule follows the name.
  def column_rule(column)
    { 'In Progress' => 'accent', 'Done' => 'success' }.fetch(column.name, 'muted')
  end
end
