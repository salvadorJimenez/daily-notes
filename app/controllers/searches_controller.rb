# frozen_string_literal: true

# Sidebar note search (notes-sidebar-improvements T10/S12): `GET
# /search?q=...` answers JSON `{"note_ids": [...], "short": true|false}` and
# the client-side `search` controller filters the NOTAS tree in place from
# those ids (the dropdown Turbo Frame + snippet rendering from T7 was
# removed — the sidebar tree itself is the result list).
#
# Matching is server-side and scoped to `current_user.notes` only
# (`Note.matching` — title OR the continuous document's text values, and
# until the legacy block discard step (continuous-editor T7e) the old
# Block contents too; see app/models/note.rb); other users' notes can
# never appear. Queries shorter than 2 characters
# answer `{"note_ids": [], "short": true}` without touching the DB.
#
# No N+1 (Bullet raises on N+1 in test): the response selects only ids.
class SearchesController < ApplicationController
  MIN_QUERY_LENGTH = 2

  # High safety cap (the old 20-result dropdown cap is gone — every match
  # must be listed so the tree can show it).
  MAX_RESULTS = 200

  # T7b/S7b defense in depth: the embedded macOS web view delivers arrow
  # keys as private-use TEXT (U+F700..U+F703 live in Co). Non-text
  # characters (Unicode classes Cc/Cf/Co/Cs/Cn) are stripped from the
  # query before the min-length check and matching, so
  # /search?q=Nota%201%EF%9C%81 finds "Nota 1" and a query made only of
  # such characters behaves like a short query (short:true, no DB query).
  NON_TEXT_CHARACTERS = /[\p{Cc}\p{Cf}\p{Co}\p{Cs}\p{Cn}]/u

  def show
    query = sanitize_query(params[:q].to_s)

    if query.length < MIN_QUERY_LENGTH
      render json: { note_ids: [], short: true }
    else
      note_ids = current_user.notes.matching(query).limit(MAX_RESULTS).ids
      render json: { note_ids: note_ids, short: false }
    end
  end

  private

  # Same classes the client strips in search_controller.js (mirrored in
  # JavaScript as /[\p{Cc}\p{Cf}\p{Co}\p{Cs}\p{Cn}]/u).
  def sanitize_query(query)
    query.gsub(NON_TEXT_CHARACTERS, '').strip
  end
end
