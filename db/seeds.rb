# frozen_string_literal: true

# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

# Development-only sample account so local work does not depend on remembering a
# hand-registered user. The password is public on purpose, so it must never be
# created outside development.
if Rails.env.development?
  dev_user = User.find_or_initialize_by(email: 'dev@example.test')
  if dev_user.new_record?
    dev_user.password = 'Test1234'
    dev_user.password_confirmation = 'Test1234'
    dev_user.skip_confirmation!
    dev_user.save!
  end

  # Sample content so a fresh clone is not an empty shell: it covers every
  # node type of the continuous document editor (continuous-editor T7c) and
  # a populated board. It is only added while the account is empty, so
  # re-running the seeds (or running them against an account you already use)
  # never adds or changes anything. It is created in one transaction, so a failure
  # cannot leave a half-seeded account that later runs would skip.
  #
  # Note content lives entirely on `notes.body` — ONE Tiptap/ProseMirror
  # document per note, validated by Notes::Document (see
  # app/models/notes/document.rb). Every shape below is exactly what the
  # editor itself serializes: text nodes carry plain strings, a list item
  # holds exactly one paragraph, a taskItem carries `checked`, cells carry
  # the three attrs the editor always serializes, a callout carries
  # variant+emoji, and a codeBlock holds unmarked plain text.
  if dev_user.folders.none? && dev_user.boards.none?
    # rubocop:disable Metrics/BlockLength -- a seed script is a flat list of records
    ActiveRecord::Base.transaction(requires_new: true) do
      welcome = dev_user.folders.create!(name: 'Primeros pasos')
      projects = dev_user.folders.create!(name: 'Proyectos')

      # Small helpers so every note body reads as a document, not as nested
      # hashes. `text` = a plain text node; `paragraph` = one paragraph of
      # text; `heading` = a level 1-3 heading.
      text = ->(value) { { 'type' => 'text', 'text' => value } }
      paragraph = ->(value) { { 'type' => 'paragraph', 'content' => [text.call(value)] } }
      heading = lambda do |level, value|
        { 'type' => 'heading', 'attrs' => { 'level' => level }, 'content' => [text.call(value)] }
      end

      welcome.notes.create!(
        title: 'Bienvenida a Daily Todo List',
        body: {
          'type' => 'doc',
          'content' => [
            heading.call(2, 'Notas y tableros en un solo lugar'),
            paragraph.call('Escribe notas en un único documento y organiza tus tareas en tableros kanban. ' \
                           'Todo se guarda solo mientras escribes.'),
            heading.call(3, 'Para empezar'),
            {
              'type' => 'taskList',
              'content' => [
                { 'type' => 'taskItem', 'attrs' => { 'checked' => true },
                  'content' => [paragraph.call('Explorar esta nota')] },
                { 'type' => 'taskItem', 'attrs' => { 'checked' => false },
                  'content' => [paragraph.call('Probar la barra de formato y el menú con /')] },
                { 'type' => 'taskItem', 'attrs' => { 'checked' => false },
                  'content' => [paragraph.call('Mover una tarjeta en el tablero "Mi semana"')] }
              ]
            },
            heading.call(3, 'Atajos del editor'),
            {
              'type' => 'bulletList',
              'content' => [
                { 'type' => 'listItem',
                  'content' => [paragraph.call('Busca en el título y en el contenido de tus notas')] },
                { 'type' => 'listItem',
                  'content' => [paragraph.call('Ordena las notas y cambia entre tema claro y oscuro')] },
                { 'type' => 'listItem',
                  'content' => [paragraph.call('Corta y pega dentro del documento para mover una parte')] }
              ]
            },
            {
              'type' => 'callout', 'attrs' => { 'variant' => 'info', 'emoji' => 'ℹ️' },
              'content' => [paragraph.call(
                'Escribe / en una línea vacía para insertar títulos, listas, tablas, código y más.'
              )]
            }
          ]
        }
      )

      welcome.notes.create!(
        title: 'Atajos y consejos',
        body: {
          'type' => 'doc',
          'content' => [
            heading.call(2, 'Cosas útiles'),
            {
              'type' => 'table',
              'content' => [
                { 'type' => 'tableRow', 'content' => [
                  { 'type' => 'tableHeader', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Acción')] },
                  { 'type' => 'tableHeader', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Cómo')] }
                ] },
                { 'type' => 'tableRow', 'content' => [
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Buscar una nota')] },
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Escribe en el buscador de la barra lateral')] }
                ] },
                { 'type' => 'tableRow', 'content' => [
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Ordenar las notas')] },
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Botón de ordenar junto a NOTAS')] }
                ] },
                { 'type' => 'tableRow', 'content' => [
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Cambiar el tema')] },
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Botón de sol/luna arriba a la derecha')] }
                ] }
              ]
            },
            {
              'type' => 'callout', 'attrs' => { 'variant' => 'exito', 'emoji' => '✅' },
              'content' => [paragraph.call(
                'Las notas se guardan automáticamente: escribe y cierra la pestaña sin miedo.'
              )]
            }
          ]
        }
      )

      projects.notes.create!(
        title: 'Plan del trimestre',
        body: {
          'type' => 'doc',
          'content' => [
            heading.call(2, 'Objetivos'),
            {
              'type' => 'table',
              'content' => [
                { 'type' => 'tableRow', 'content' => [
                  { 'type' => 'tableHeader', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Objetivo')] },
                  { 'type' => 'tableHeader', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Estado')] }
                ] },
                { 'type' => 'tableRow', 'content' => [
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Publicar la primera versión')] },
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('En curso')] }
                ] },
                { 'type' => 'tableRow', 'content' => [
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Escribir la documentación')] },
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Pendiente')] }
                ] },
                { 'type' => 'tableRow', 'content' => [
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Recoger comentarios')] },
                  { 'type' => 'tableCell', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                    'content' => [paragraph.call('Pendiente')] }
                ] }
              ]
            },
            heading.call(3, 'Notas del sprint'),
            {
              'type' => 'codeBlock', 'attrs' => { 'language' => 'ruby' },
              'content' => [text.call('def priorities\n  %w[lanzar medir aprender]\nend')]
            },
            {
              'type' => 'callout', 'attrs' => { 'variant' => 'advertencia', 'emoji' => '⚠️' },
              'content' => [paragraph.call('No abrir el registro antes de tener la primera versión lista.')]
            }
          ]
        }
      )

      projects.notes.create!(
        title: 'Ideas',
        body: {
          'type' => 'doc',
          'content' => [
            paragraph.call('Cosas que quiero probar más adelante.'),
            {
              'type' => 'bulletList',
              'content' => [
                { 'type' => 'listItem', 'content' => [paragraph.call('Etiquetas para las notas')] },
                { 'type' => 'listItem', 'content' => [paragraph.call('Recordatorios con fecha')] },
                { 'type' => 'listItem', 'content' => [paragraph.call('Exportar una nota a Markdown')] }
              ]
            }
          ]
        }
      )

      week = dev_user.boards.create!(name: 'Mi semana')
      todo, doing, done = week.columns.first(3)
      raise 'Board "Mi semana" needs its three default columns' unless done

      todo.tasks.create!(name: 'Planificar la semana', description: 'Elegir tres prioridades.')
      todo.tasks.create!(name: 'Responder correos pendientes')
      doing.tasks.create!(name: 'Escribir el informe', description: 'Primer borrador listo para revisión.')
      done.tasks.create!(name: 'Configurar el entorno de desarrollo')
    end
    # rubocop:enable Metrics/BlockLength
  end
end
