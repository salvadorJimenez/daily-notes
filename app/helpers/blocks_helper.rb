# frozen_string_literal: true

# WU4 block CRUD view helpers.
module BlocksHelper
  # spec: note-editor "Checklist item checkbox is toggleable in static
  # render ... without opening the full edit form" — the static checkbox
  # button submits only the toggled index and its new `checked` value (not
  # the full items array reconstructed from this render), via the same
  # `PATCH /blocks/:id` endpoint the full edit form uses (no separate
  # toggle endpoint). `BlocksController#update` applies this minimal change
  # against the block's CURRENT persisted content (re-read from the DB),
  # so a sibling item edited between this page's last render and this
  # toggle is not clobbered by stale render-time data.
  def checklist_toggle_params(block, toggled_index)
    item = block.content['items'][toggled_index]

    { block: { toggle: { index: toggled_index, checked: item['checked'] ? '0' : '1' } } }
  end
end
