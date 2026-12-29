# frozen_string_literal: true

# Every place where text is typed and sent (spec/system/failed_responses_spec.rb):
# how to get there, how to send it, where the message goes and whether the
# server holds it. The lambdas run in the example, with `instance_exec`.
module FailedSaveSurfaces
  TYPED = 'Texto escrito'

  # One place where text is typed and sent: how to get there, how to send it,
  # where the message goes and whether the server holds it.
  Surface = Struct.new(:name, :failed, :open, :field, :submit, :message, :stored, :gone, :db_stub,
                       keyword_init: true)

  def self.dialog_surface(name, **attributes)
    Surface.new(name: name, failed: 'No se pudo guardar.',
                submit: -> { within(dialog) { click_button 'Guardar' } },
                message: '.task-detail-dialog__error', **attributes)
  end

  # `form` is the rename form's place when it is not inside `row` alone.
  def self.rename_surface(name, row:, record:, form: row, **options)
    Surface.new(name: name, failed: 'No se pudo guardar.', **rename_steps(row, form, options[:page_of]),
                **record_checks(record, options.fetch(:attribute, :name), options.fetch(:save, :update!)))
  end

  def self.rename_steps(row, form, page_of)
    field = -> { find("#{instance_exec(&form)} .inline-form__input") }
    {
      open: -> { open_rename(page_of ? instance_exec(&page_of) : board_path(board), instance_exec(&row)) },
      field: field, submit: -> { instance_exec(&field).send_keys(:enter) },
      message: -> { "#{instance_exec(&form)} .inline-form__error" }
    }
  end

  def self.record_checks(record, attribute, save)
    {
      stored: -> { instance_exec(&record).reload.public_send(attribute) == TYPED },
      gone: -> { instance_exec(&record).destroy! },
      db_stub: -> { [instance_exec(&record).class, save] }
    }
  end

  def self.create_surface(name, add_label, row_class, model)
    field = -> { find("#{row_class} .inline-form__input") }
    Surface.new(
      name: name, failed: 'No se pudo crear.', field: field,
      open: -> { open_new_row(add_label) },
      submit: -> { instance_exec(&field).send_keys(:enter) },
      message: "#{row_class} .inline-form__error",
      stored: -> { model.exists?(name: TYPED) },
      db_stub: -> { [model, :save!] }
    )
  end

  ALL = [
    dialog_surface(
      'the task detail dialog',
      open: lambda {
        visit board_path(board)
        find('.task-card__name', text: 'Revisar PR').click
        expect(page).to have_selector(dialog)
      },
      field: -> { find('#task_name') },
      stored: -> { task.reload.name == TYPED },
      gone: -> { task.destroy! }
    ),
    dialog_surface(
      'the task creation dialog',
      open: lambda {
        visit board_path(board)
        find("#add-task-#{todo.id} .add-task__trigger").click
        within("#add-task-#{todo.id}") { click_button 'Más opciones' }
        expect(page).to have_selector('#new_task_name:focus')
      },
      field: -> { find('#new_task_name') },
      stored: -> { Task.exists?(name: TYPED) },
      gone: -> { todo.destroy! }
    ),
    Surface.new(
      name: 'the card composer', failed: 'No se pudo agregar la tarjeta.',
      open: lambda {
        visit board_path(board)
        find("#add-task-#{todo.id} .add-task__trigger").click
      },
      field: -> { find("#add-task-#{todo.id} .composer__field") },
      submit: -> { find("#add-task-#{todo.id} .composer__field").send_keys(:enter) },
      message: -> { "#add-task-#{todo.id} .composer__error" },
      stored: -> { Task.exists?(name: TYPED) },
      gone: -> { todo.destroy! },
      db_stub: -> { [Task, :save!] }
    ),
    Surface.new(
      name: 'the column composer', failed: 'No se pudo crear la columna.',
      open: lambda {
        visit board_path(board)
        find('#add-column-affordance .column__add-trigger').click
      },
      field: -> { find('#add-column-affordance .composer__field') },
      submit: -> { find('#add-column-affordance .composer__field').send_keys(:enter) },
      message: '#add-column-affordance .composer__error',
      stored: -> { Column.exists?(name: TYPED) },
      gone: -> { board.destroy! },
      db_stub: -> { [Column, :save!] }
    ),
    rename_surface('a folder rename', row: -> { "#folder_#{folder.id}" }, record: -> { folder },
                                      form: -> { "#folder_#{folder.id} > .folder__inline-form" }),
    rename_surface('a note rename', row: -> { "#note_#{note.id}" }, record: -> { note }, attribute: :title,
                                    page_of: -> { note_path(note) }),
    rename_surface('a board rename', row: -> { "#board_#{board.id}" }, record: -> { board }),
    rename_surface('a column rename', row: -> { "#column_#{todo.id}" }, record: -> { todo },
                                      form: -> { "#column_#{todo.id} > .column__inline-form" }),
    rename_surface('a card rename', row: -> { "#task_#{task.id}" }, record: -> { task }, save: :save!),
    create_surface('the new folder row', 'Nueva carpeta', '#new-folder-form', Folder),
    create_surface('the new board row', 'Nuevo tablero', '#new-board-form', Board)
  ].freeze
end
