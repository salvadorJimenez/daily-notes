# Review Ledger — boards-core

## sdd/boards-core-03-task-detail (PR3, vs 4790666) — R2 Readability

Sweep 1: 0 findings. Sweep 2 (confirmation): 0 findings. Loop stopped (N=1 dry sweep allowed for R2).

| id | lens | location | severity | status | evidence |
|----|------|----------|----------|--------|----------|
| (none) | readability | — | — | info | No findings — see notes below |

### Notes
- `app/controllers/tasks_controller.rb` `move_to_selected_column` (:117-127) and `set_task` (:136-139): the
  cross-board move guard uses `@task.board.columns.find(task_update_params[:column_id])` — deliberately NOT
  `current_user.columns.find`. This is documented in-place with an explicit comment block explaining that a
  crafted `column_id` from a different board (even one the same user owns) must 404 via
  `ActiveRecord::RecordNotFound`, not silently move the task. Comment is clear and would survive a naive
  future refactor attempting to "simplify" the lookup back to `current_user.columns`.
- `task_render_streams` (:94-111): remove+append vs in-place replace is well-commented, and the target id
  (`"column-#{@task.column_id}-tasks"`) matches the existing `id="column-<%= column.id %>-tasks"` container in
  `app/views/columns/_column.html.erb`. Not a hacky bolt-on; reuses the existing `tasks/task` partial and
  turbo_stream helpers already established in `create`.
- `app/views/tasks/show.html.erb` follows the same `<dialog>` + `dialog_controller.js` + turbo_frame pattern as
  `app/views/delete_confirmations/_dialog.html.erb` (same data-controller/data-action wiring, same
  hidden-until-submit-fail error `<p>`), no divergent pattern introduced.
- `app/assets/stylesheets/task_detail.css` (152 lines) uses only existing `--color-*` tokens from `theme.css`;
  no new/duplicate tokens introduced.
- No commented-out code, no debug statements (`binding.pry`/`console.log`/`TODO`/`FIXME`), no unused imports
  found in the diff.
- `PLAIN_DELETE_COPY` reused from the existing `DeleteConfirmable` concern (no duplicated string literal).

Status: clean pass, no action required.
