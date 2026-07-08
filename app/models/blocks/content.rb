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
      class_name = CLASS_NAMES.fetch(block.block_type)
      "Blocks::Content::#{class_name}".constantize.new(block.content)
    end
  end
end
