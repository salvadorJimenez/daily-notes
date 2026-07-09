# frozen_string_literal: true

# WU4 block CRUD view helpers.
module BlocksHelper
  # spec: note-editor "Checklist item checkbox is toggleable in static
  # render ... without opening the full edit form" — the static checkbox
  # button re-submits every item with only the clicked item's `checked`
  # flag flipped, via the same `PATCH /blocks/:id` endpoint the full edit
  # form uses (no separate toggle endpoint). Explicit index keys (not `[]`)
  # so `Blocks::Content::Checklist.from_params` can rebuild the array in
  # order — see `Blocks::Content::Base.ordered_array`.
  def checklist_toggle_params(block, toggled_index)
    items = block.content['items'].each_with_index.to_h do |item, index|
      checked = index == toggled_index ? !item['checked'] : item['checked']
      [index.to_s, { text: item['text'], checked: checked ? '1' : '0' }]
    end

    { block: { content: { items: items } } }
  end
end
