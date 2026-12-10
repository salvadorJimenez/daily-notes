# frozen_string_literal: true

# Sidebar search (notes-sidebar-improvements T7/S7, decision L3/L14 "Caja en
# el sidebar, busca en título y contenido"): `GET /search?q=...` renders the
# contents of the sidebar's "search-results" Turbo Frame. The request is a
# Turbo Frame request (Turbo-Frame header, set by the frame's Stimulus
# controller), so turbo-rails renders it inside its minimal frame layout
# automatically — no layout opt-out needed here.
#
# Matching is server-side and scoped to `current_user.notes` only
# (`Note.matching` — title OR block string values, see app/models/note.rb);
# other users' notes can never appear. Queries shorter than 2 characters
# render the frame with a hint and touch nothing in the DB beyond the
# sidebar preloads.
#
# No N+1 (Bullet raises on N+1 in test): notes preload their folders, and
# the snippet pass reads the matched notes' blocks in ONE extra query,
# grouped in memory.
class SearchesController < ApplicationController
  MIN_QUERY_LENGTH = 2
  MAX_RESULTS = 20

  # Snippet window (searches/_result): ~80 characters around the first
  # matching string value — half the window left of the match start.
  SNIPPET_WINDOW = 80
  SNIPPET_LEFT_CONTEXT = 30

  def show
    @query = params[:q].to_s.strip

    if @query.length < MIN_QUERY_LENGTH
      @notes = Note.none
      @snippets = {}
    else
      @notes = current_user.notes.matching(@query).limit(MAX_RESULTS).includes(:folder)
      @snippets = snippets_for(@notes, @query)
    end
  end

  private

  # First matching string value per note, for the content-match snippet.
  # Snippets are only for content matches: a note matched solely by its
  # title has no content hit to quote, so it renders without one.
  def snippets_for(notes, term)
    blocks = Block.where(note_id: notes.map(&:id)).order(:position, :id).to_a
    blocks_by_note = blocks.group_by(&:note_id)

    notes.filter_map do |note|
      value = first_matching_value(blocks_by_note[note.id] || [], term)

      [note.id, snippet(value, term)] if value
    end.to_h
  end

  def first_matching_value(blocks, term)
    values = blocks.flat_map { |block| string_values(block.content) }

    values.find { |text| text.downcase.include?(term.downcase) }
  end

  # Ruby mirror of the SQL expansion in Note.matching (values only, keys
  # never — booleans/containers skipped), so the snippet quotes the same
  # string value the SQL matched. Blocks' content shapes are validated by
  # Blocks::Content::*, so only Hash/Array/String nodes occur here.
  def string_values(node)
    case node
    when Hash then node.values.flat_map { |child| string_values(child) }
    when Array then node.flat_map { |child| string_values(child) }
    when String then [node]
    else []
    end
  end

  # Up to ~80 characters of `value` centered on the first match, with
  # ellipses marking the trimmed sides.
  def snippet(value, term)
    start = [value.downcase.index(term.downcase) - SNIPPET_LEFT_CONTEXT, 0].max
    stop = start + SNIPPET_WINDOW
    trimmed = value[start...stop]

    trimmed = "…#{trimmed}" if start.positive?
    trimmed = "#{trimmed}…" if stop < value.length
    trimmed
  end
end
