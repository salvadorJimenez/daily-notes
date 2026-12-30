# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_30_010000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "blocks", force: :cascade do |t|
    t.integer "block_type", null: false
    t.jsonb "content", default: {}, null: false
    t.datetime "created_at", null: false
    t.bigint "note_id", null: false
    t.integer "position", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["note_id", "position"], name: "index_blocks_on_note_id_and_position", unique: true
    t.index ["note_id"], name: "index_blocks_on_note_id"
    t.index ["user_id"], name: "index_blocks_on_user_id"
  end

  create_table "boards", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.integer "position", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id", "position"], name: "index_boards_on_user_id_and_position", unique: true
    t.index ["user_id"], name: "index_boards_on_user_id"
  end

  create_table "checklist_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "done", default: false, null: false
    t.bigint "task_id", null: false
    t.string "text", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["task_id"], name: "index_checklist_items_on_task_id"
    t.index ["user_id"], name: "index_checklist_items_on_user_id"
  end

  create_table "columns", force: :cascade do |t|
    t.bigint "board_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.integer "position", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["board_id", "position"], name: "index_columns_on_board_id_and_position", unique: true
    t.index ["board_id"], name: "index_columns_on_board_id"
    t.index ["user_id"], name: "index_columns_on_user_id"
  end

  create_table "folders", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id", "position"], name: "index_folders_on_user_id_and_position"
    t.index ["user_id"], name: "index_folders_on_user_id"
  end

  create_table "labels", force: :cascade do |t|
    t.bigint "board_id", null: false
    t.string "color", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index "board_id, lower((name)::text)", name: "index_labels_on_board_id_and_lower_name", unique: true
    t.index ["board_id"], name: "index_labels_on_board_id"
    t.index ["user_id"], name: "index_labels_on_user_id"
  end

  create_table "notes", force: :cascade do |t|
    t.string "body_editor_session"
    t.integer "body_version", default: 1, null: false
    t.datetime "created_at", null: false
    t.bigint "folder_id", null: false
    t.integer "font_family", default: 0, null: false
    t.integer "position", default: 0, null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.jsonb "body", default: {"type" => "doc", "content" => []}, null: false
    t.index ["folder_id", "position"], name: "index_notes_on_folder_id_and_position"
    t.index ["folder_id"], name: "index_notes_on_folder_id"
    t.index ["user_id"], name: "index_notes_on_user_id"
  end

  create_table "task_labels", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "label_id", null: false
    t.bigint "task_id", null: false
    t.datetime "updated_at", null: false
    t.index ["label_id"], name: "index_task_labels_on_label_id"
    t.index ["task_id", "label_id"], name: "index_task_labels_on_task_id_and_label_id", unique: true
  end

  create_table "tasks", force: :cascade do |t|
    t.bigint "board_id", null: false
    t.bigint "column_id", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.date "due_on"
    t.string "edit_token"
    t.integer "edit_version", default: 1, null: false
    t.string "name", null: false
    t.integer "position", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["board_id"], name: "index_tasks_on_board_id"
    t.index ["column_id", "position"], name: "index_tasks_on_column_id_and_position", unique: true
    t.index ["column_id"], name: "index_tasks_on_column_id"
    t.index ["user_id"], name: "index_tasks_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "board_view", default: "cards", null: false
    t.datetime "confirmation_sent_at"
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "note_font", default: "sans", null: false
    t.string "note_line_height", default: "normal", null: false
    t.string "note_text_size", default: "md", null: false
    t.string "note_width", default: "normal", null: false
    t.string "notes_sort", default: "created_asc", null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.boolean "skip_note_delete_confirmation", default: false, null: false
    t.string "unconfirmed_email"
    t.datetime "updated_at", null: false
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "blocks", "notes"
  add_foreign_key "blocks", "users"
  add_foreign_key "boards", "users"
  add_foreign_key "checklist_items", "tasks"
  add_foreign_key "checklist_items", "users"
  add_foreign_key "columns", "boards"
  add_foreign_key "columns", "users"
  add_foreign_key "folders", "users"
  add_foreign_key "labels", "boards"
  add_foreign_key "labels", "users"
  add_foreign_key "notes", "folders"
  add_foreign_key "notes", "users"
  add_foreign_key "task_labels", "labels"
  add_foreign_key "task_labels", "tasks"
  add_foreign_key "tasks", "boards"
  add_foreign_key "tasks", "columns"
  add_foreign_key "tasks", "users"
end
