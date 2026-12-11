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

  # Sample content so a fresh clone is not an empty shell: it covers every block
  # type and a populated board. It is only added while the account is empty, so
  # re-running the seeds (or running them against an account you already use)
  # never adds or changes anything. It is created in one transaction, so a failure
  # cannot leave a half-seeded account that later runs would skip.
  if dev_user.folders.none? && dev_user.boards.none?
    # rubocop:disable Metrics/BlockLength -- a seed script is a flat list of records
    ActiveRecord::Base.transaction(requires_new: true) do
      welcome = dev_user.folders.create!(name: 'Primeros pasos')
      projects = dev_user.folders.create!(name: 'Proyectos')

      tour = welcome.notes.create!(title: 'Bienvenida a Daily Todo List')
      tour.blocks.create!(block_type: 'heading', content: { 'text' => 'Notas y tableros en un solo lugar' })
      tour.blocks.create!(block_type: 'paragraph',
                          content: { 'text' => 'Escribe notas con bloques y organiza tus tareas en tableros kanban. ' \
                                               'Haz clic en cualquier bloque para editarlo; se guarda solo.' })
      tour.blocks.create!(block_type: 'checklist',
                          content: { 'items' => [{ 'text' => 'Explorar esta nota', 'checked' => true },
                                                 { 'text' => 'Reordenar un bloque arrastrándolo', 'checked' => false },
                                                 { 'text' => 'Mover una tarjeta en el tablero "Mi semana"',
                                                   'checked' => false }] })
      tour.blocks.create!(block_type: 'bulleted_list',
                          content: { 'items' => ['Arrastra y suelta bloques, columnas y tarjetas',
                                                 'Busca en el título y en el contenido de tus notas',
                                                 'Ordena las notas y cambia entre tema claro y oscuro'] })

      tips = welcome.notes.create!(title: 'Atajos y consejos')
      tips.blocks.create!(block_type: 'heading', content: { 'text' => 'Cosas útiles' })
      tips.blocks.create!(block_type: 'table',
                          content: { 'columns' => %w[Acción Cómo],
                                     'rows' => [['Buscar una nota', 'Escribe en el buscador de la barra lateral'],
                                                ['Ordenar las notas', 'Botón de ordenar junto a NOTAS'],
                                                ['Cambiar el tema', 'Botón de sol/luna arriba a la derecha']] })

      plan = projects.notes.create!(title: 'Plan del trimestre')
      plan.blocks.create!(block_type: 'heading', content: { 'text' => 'Objetivos' })
      plan.blocks.create!(block_type: 'table',
                          content: { 'columns' => %w[Objetivo Estado],
                                     'rows' => [['Publicar la primera versión', 'En curso'],
                                                ['Escribir la documentación', 'Pendiente'],
                                                ['Recoger comentarios', 'Pendiente']] })

      ideas = projects.notes.create!(title: 'Ideas')
      ideas.blocks.create!(block_type: 'paragraph', content: { 'text' => 'Cosas que quiero probar más adelante.' })
      ideas.blocks.create!(block_type: 'bulleted_list',
                           content: { 'items' => ['Etiquetas para las notas', 'Recordatorios con fecha',
                                                  'Exportar una nota a Markdown'] })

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
