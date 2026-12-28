# frozen_string_literal: true

# boards-redesign B4 (S2): the optional "Fecha límite" of a task.
class AddDueOnToTasks < ActiveRecord::Migration[8.1]
  def change
    add_column :tasks, :due_on, :date
  end
end
