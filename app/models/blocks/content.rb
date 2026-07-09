# frozen_string_literal: true

module Blocks
  # Dispatches a `Block` to the PORO that knows how to validate its
  # `content` JSONB shape for the block's `block_type`. Keeps per-type shape
  # rules out of the `Block` model itself (see `Theming::Preference` for the
  # same PORO discipline applied elsewhere in the app).
  module Content
    CLASS_NAMES = {
      'paragraph' => 'Paragraph',
      'heading' => 'Heading',
      'checklist' => 'Checklist',
      'bulleted_list' => 'BulletedList',
      'table' => 'Table'
    }.freeze

    def self.for(block)
      class_for(block.block_type).new(block.content)
    end

    # WU4 (block CRUD): `create`/`update` need the PORO class from a bare
    # `block_type` string, before any `Block` record exists (create) or
    # without re-fetching one (update already has `@block`, but this keeps
    # both call sites symmetric).
    def self.class_for(block_type)
      class_name = CLASS_NAMES.fetch(block_type)
      "Blocks::Content::#{class_name}".constantize
    end
  end
end
