# frozen_string_literal: true

# Task CRUD (boards-core WU2, spec: board-view "Inline quick-add for task
# cards per column"). `create` is the name-only fast path — no
# `description`, no modal (the full Task Detail modal is WU3's
# `tasks#show`). `Task#default_name` (before_validation) defaults a
# blank/missing name to "Sin título" before the presence check ever runs —
# so `create!` is used directly (mirrors ColumnsController). `position` is
# assigned by `Positionable` (append-only, max + 1), not computed here.
# DB-level write failures are still handled by `WriteFailureHandling`.
class TasksController < ApplicationController
  include WriteFailureHandling

  before_action :set_column, only: [:create]

  def create
    @task = @column.tasks.create!(task_params)

    render turbo_stream: [
      turbo_stream.append("column-#{@column.id}-tasks", partial: 'tasks/task', locals: { task: @task }),
      turbo_stream.replace("add-task-#{@column.id}", partial: 'columns/add_task', locals: { column: @column })
    ]
  end

  private

  # Scoped to `current_user.columns` so appending a task to another user's
  # column raises `ActiveRecord::RecordNotFound` (404).
  def set_column
    @column = current_user.columns.find(params.expect(:column_id))
  end

  # `:name` only — `description` stays blank, per the quick-add fast path.
  def task_params
    params.expect(task: [:name])
  end
end
