# frozen_string_literal: true

# Root landing page (notes-core WU2 app-shell): renders the persistent
# sidebar (via SidebarNavigable/layout) plus an empty main panel until a
# Note or Board is selected (spec: app-shell "Main panel shows an empty
# state with nothing selected"). Real note content (position-ordered
# blocks) arrives in WU3 (#show).
class NotesController < ApplicationController
  def index; end
end
