// Sidebar note search (notes-sidebar-improvements T10/S12, replacing the
// T7 dropdown; T7b/S7b text-only input + keyboard semantics kept).
//
// Debounces the search input (~250 ms) and, for sanitized queries of 2+
// characters, fetches GET /search?q=... (JSON note ids, see
// SearchesController) and filters the NOTAS tree IN PLACE — no dropdown:
// every note row not in the id set gets `.search-hidden`, folders left
// without visible notes are hidden, folders with matches are opened, the
// NOTAS section is expanded if it was collapsed, and a "Sin resultados"
// line shows when nothing matches. Clearing the input (typing, the native
// clear button, Escape) restores the FULL tree exactly as it was.
//
// T7b/S7b: the embedded macOS web view delivers arrow keys as private-use
// TEXT (U+F700 up, U+F701 down, U+F702/F703 left/right), so every input
// event strips non-text characters (Unicode classes Cc/Cf/Co/Cs/Cn) from
// the value first; U+F700/U+F701 act as ArrowUp/ArrowDown navigation
// before being dropped. Keyboard semantics now run over the tree: the
// input is a combobox whose list is the note links themselves
// (aria-activedescendant points at `note-link-<id>`), ArrowUp/ArrowDown
// move the active highlight through the VISIBLE matching links (wrapping),
// Enter opens the active one — or the first when nothing is active, and
// nothing when there are no matches. The active state is re-applied by id
// when a new result set keeps the note visible (race fix from T7b).
// Clicking a match stays a normal full-page link visit.
//
// T12/S15: the ACTIVE term persists in sessionStorage under a per-user key
// (`dtl.sidebar-search.v1.<user id>`, same guarded pattern as the sidebar
// state) so it survives opening a found note: the Turbo Drive body swap
// re-renders the full tree, and on every connect the term is put back in
// the input and the search re-run IMMEDIATELY (no debounce) so the found
// notes stay listed. It is removed only on an EXPLICIT clear — Escape,
// the native clear (x) button (which fires an input event with an empty
// value), the text going below 2 characters — and when the user signs out
// (the sidebar logout form's submit clears it, so a later login in the
// same tab never starts filtered). Navigation, reloads and note clicks
// never clear it. Interplay with the T9 sidebar state: sidebar-state
// connects FIRST (parent element before this child) and restores before
// the filter is re-applied, so the pre-filter capture below sees the
// restored state; sidebar-state keeps NOT saving while the filter is
// active (data-search-active), so the remembered state stays pre-search.
// Known limitation: between the Turbo render and the fetch response the
// tree is briefly unfiltered (the tree cannot be hidden until the ids
// arrive without CSS edits, which are out of scope here; the flash is one
// round trip).
// Open note while filtering (S5 rule, least surprising choice): the open
// note's row shows ONLY when it matches the filter — a non-matching open
// note stays hidden like every other non-match, and nothing breaks.
import { Controller } from "@hotwired/stimulus"

// Non-text Unicode classes: control (Cc), format (Cf), private-use (Co —
// includes the macOS function keys U+F700..U+F8FF), surrogate (Cs) and
// unassigned (Cn). Letters, digits, spaces, punctuation, accents and
// emoji are all outside these classes and preserved.
const NON_TEXT = /[\p{Cc}\p{Cf}\p{Co}\p{Cs}\p{Cn}]/u

// Per-user sessionStorage key prefix for the ACTIVE search term (T12/S15);
// the sidebar <aside> carries `data-sidebar-state-user-id-value` (added for
// the T9 sidebar state) and the user id is read from there.
const TERM_STORAGE_PREFIX = 'dtl.sidebar-search.v1'

// macOS function-key code points delivered as text input instead of
// keydown events — they must navigate, not become input.
const FUNCTION_KEY_UP = 0xf700
const FUNCTION_KEY_DOWN = 0xf701

// Strips every non-text character (NON_TEXT) from `raw`, reporting how
// many UTF-16 units were removed before `caret` (so the caret can be
// restored without jumping to the end) and which macOS function keys
// occurred (each acting as an ArrowUp/ArrowDown keypress).
function sanitize(raw, caret) {
  let value = ""
  let removedBeforeCaret = 0
  let index = 0
  const navigations = []

  for (const char of raw) {
    if (NON_TEXT.test(char)) {
      const code = char.codePointAt(0)
      if (code === FUNCTION_KEY_UP) navigations.push("up")
      if (code === FUNCTION_KEY_DOWN) navigations.push("down")
      if (index < caret) removedBeforeCaret += char.length
    } else {
      value += char
    }
    index += char.length
  }

  return { value, removedBeforeCaret, navigations }
}

export default class extends Controller {
  static targets = ["input"]
  static values = { url: String, minLength: { type: Number, default: 2 }, debounceMs: { type: Number, default: 250 } }

  connect() {
    this.debounceTimeout = null
    this.lastQuery = ""
    this.sequence = 0
    this.filterActive = false
    this.activeId = null
    this.savedState = null
    this.restoring = false
    this.onKeydown = (event) => this.handleKeydown(event)
    this.inputTarget.addEventListener("keydown", this.onKeydown)
    this.bindLogoutForm()
    this.restoreStoredTerm()
  }

  disconnect() {
    clearTimeout(this.debounceTimeout)
    this.inputTarget.removeEventListener("keydown", this.onKeydown)
    if (this.logoutForm) this.logoutForm.removeEventListener("submit", this.onLogoutSubmit)
  }

  // T12/S15: signing out clears the stored term, so a later login in the
  // same tab never starts with the previous account's filter.
  bindLogoutForm() {
    this.onLogoutSubmit = () => this.clearStoredTerm()
    const button = this.sidebarElement && this.sidebarElement.querySelector(".sidebar-user-row__logout")
    this.logoutForm = button && button.closest("form")
    if (this.logoutForm) this.logoutForm.addEventListener("submit", this.onLogoutSubmit)
  }

  // T12/S15: after every Turbo render and on full page loads, put a
  // persisted term back in the input and re-run the search immediately
  // (no debounce) so the found notes stay listed after opening one. The
  // sidebar-state controller has already restored by now (it connects
  // first), so the pre-filter capture in applyResults sees the restored
  // state. The just-opened note is scrolled into view only after the
  // response applies (restoring flag in applyResults) — before that its
  // position in the filtered tree is not known.
  restoreStoredTerm() {
    const term = this.readStoredTerm().trim()
    if (term.length < this.minLengthValue) return

    this.inputTarget.value = term
    this.lastQuery = term
    this.restoring = true
    this.search(term)
  }

  input() {
    const input = this.inputTarget
    const raw = input.value
    const caret = input.selectionStart ?? raw.length
    const { value, removedBeforeCaret, navigations } = sanitize(raw, caret)

    if (value !== raw) {
      // Non-text characters were stripped: rewrite the value keeping the
      // caret sensible (no jump to the end when editing mid-text).
      input.value = value
      const nextCaret = Math.max(0, caret - removedBeforeCaret)
      input.setSelectionRange(nextCaret, nextCaret)
    }

    // Each macOS function key acts as a navigation keypress.
    navigations.forEach((direction) => this.moveActive(direction))

    // Only re-query when the results on screen do not already reflect the
    // sanitized value (an arrow key appended to a clean query must
    // navigate the existing results, not refetch them).
    if (value.trim() === this.lastQuery) return

    this.scheduleQuery(value)
  }

  // Escape clears the input and restores the full tree (spec decision
  // L14/L27) — drop the pending debounce, invalidate in-flight fetches and
  // clear the persisted term (T12/S15: Escape is an explicit clear).
  clear() {
    clearTimeout(this.debounceTimeout)
    this.clearStoredTerm()
    this.inputTarget.value = ""
    this.restoreTree()
  }

  handleKeydown(event) {
    if (!this.filterActive) return // no results to navigate: native caret behavior
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault()
      this.moveActive(event.key === "ArrowDown" ? "down" : "up")
    } else if (event.key === "Enter") {
      event.preventDefault()
      this.openActive()
    }
  }

  scheduleQuery(value) {
    clearTimeout(this.debounceTimeout)
    const query = value.trim()

    if (query.length < this.minLengthValue) {
      // T12/S15: a shorter-than-2-characters text counts as cleared — the
      // native clear (x) button and deleting the text both land here.
      this.clearStoredTerm()
      this.restoreTree()
      return
    }

    this.saveTerm(query)
    this.debounceTimeout = setTimeout(() => this.search(query), this.debounceMsValue)
  }

  search(query) {
    this.lastQuery = query
    // Sequence number so a slower, older response can never overwrite a
    // newer one: every fetch bumps the sequence and only the response of
    // the LATEST sequence is applied.
    this.sequence += 1
    const sequence = this.sequence

    fetch(`${this.urlValue}?q=${encodeURIComponent(query)}`, {
      headers: { Accept: "application/json" }
    })
      .then((response) => {
        if (!response.ok) throw new Error(`unexpected status ${response.status}`)
        return response.json()
      })
      .then((data) => {
        if (sequence !== this.sequence) return
        if (data.short) {
          this.restoreTree()
        } else {
          this.applyResults(data.note_ids)
        }
      })
      .catch(() => {
        // Network/HTTP errors are ignored silently, leaving the tree as is.
      })
  }

  // The sidebar element (the `sidebar-state` controller's element) — the
  // tree, the NOTAS section and the empty-state line all live in it.
  get sidebarElement() {
    return this.element.closest(".sidebar")
  }

  folderElements() {
    // The hidden inline-create row is also an `li.folder`, but not a real folder.
    return Array.from(this.sidebarElement.querySelectorAll("li.folder[id]:not(.folder--inline-form)"))
  }

  // Visible matching note links: rows and folders hidden by the filter are
  // excluded. TABLEROS rows are `li.board`, never `li.note` — not filtered.
  visibleLinks() {
    return Array.from(this.sidebarElement.querySelectorAll("li.note:not(.search-hidden) .note__link"))
      .filter((link) => {
        const folder = link.closest("li.folder")
        return !folder || !folder.classList.contains("search-hidden")
      })
  }

  // Applies a result set (T10/S12). The FIRST application captures the
  // pre-filter state so clearing can restore the full tree exactly.
  applyResults(ids) {
    const sidebar = this.sidebarElement
    if (!this.filterActive) this.capturePreFilterState(sidebar)
    this.filterActive = true
    sidebar.setAttribute("data-search-active", "true")
    this.inputTarget.setAttribute("aria-expanded", "true")

    const idSet = new Set(ids.map(String))
    const foldersWithMatches = new Set()
    let visibleCount = 0

    sidebar.querySelectorAll("li.note[data-note-id]").forEach((row) => {
      const visible = idSet.has(row.dataset.noteId)
      row.classList.toggle("search-hidden", !visible)
      if (visible) {
        visibleCount += 1
        const folder = row.closest("li.folder")
        if (folder) foldersWithMatches.add(folder)
      }
    })

    this.folderElements().forEach((folder) => {
      const hasMatch = foldersWithMatches.has(folder)
      folder.classList.toggle("search-hidden", !hasMatch)
      if (hasMatch) this.setCollapsed(folder, false)
    })

    const emptyState = sidebar.querySelector(".notes-search-empty")
    if (emptyState) emptyState.hidden = visibleCount > 0

    // Expand the NOTAS section (results must never be hidden) and scroll
    // the matches into view.
    const notas = sidebar.querySelector(".sidebar-section.notas")
    if (notas) {
      this.setCollapsed(notas, false)
      notas.scrollTop = 0
    }

    // Re-apply the active highlight by id (T7b race fix): keep it when the
    // note is still visible in the new result set, reset otherwise.
    if (this.activeId) {
      const row = sidebar.querySelector(`li.note[data-note-id="${CSS.escape(this.activeId)}"]`)
      const folder = row && row.closest("li.folder")
      if (row && !row.classList.contains("search-hidden") &&
          (!folder || !folder.classList.contains("search-hidden"))) {
        this.activateLink(row.querySelector(".note__link"))
      } else {
        this.resetActive()
      }
    }

    // T12/S15: right after a persisted restore the just-opened note (S9
    // highlight) may sit below the fold inside the filtered tree — scroll
    // it in once. Typing later must NOT yank the scroll around.
    if (this.restoring) {
      this.restoring = false
      const current = sidebar.querySelector('a[aria-current="page"]')
      const currentRow = current && current.closest("li.note")
      if (current && currentRow && !currentRow.classList.contains("search-hidden")) {
        current.scrollIntoView({ block: "nearest" })
      }
    }
  }

  capturePreFilterState(sidebar) {
    const notas = sidebar.querySelector(".sidebar-section.notas")
    this.savedState = {
      folders: new Map(this.folderElements().map((folder) => [folder, folder.classList.contains("collapsed")])),
      notasCollapsed: notas ? notas.classList.contains("collapsed") : false,
      notasScrollTop: notas ? notas.scrollTop : 0
    }
  }

  // Restores the FULL tree exactly as it was before the filter (T10/S12):
  // row visibility, folder open/closed state, NOTAS section state and
  // scroll, empty-state line hidden — and invalidates any in-flight
  // response so a late reply can never re-apply a cleared filter.
  restoreTree() {
    this.sequence += 1
    this.lastQuery = ""
    this.resetActive()

    if (this.filterActive) {
      const sidebar = this.sidebarElement
      sidebar.querySelectorAll("li.note.search-hidden").forEach((row) => row.classList.remove("search-hidden"))

      this.folderElements().forEach((folder) => {
        folder.classList.remove("search-hidden")
        const saved = this.savedState.folders.get(folder)
        if (typeof saved === "boolean" && folder.classList.contains("collapsed") !== saved) {
          this.setCollapsed(folder, saved)
        }
      })

      const notas = sidebar.querySelector(".sidebar-section.notas")
      if (notas) {
        this.setCollapsed(notas, this.savedState.notasCollapsed)
        notas.scrollTop = this.savedState.notasScrollTop
      }

      const emptyState = sidebar.querySelector(".notes-search-empty")
      if (emptyState) emptyState.hidden = true

      sidebar.removeAttribute("data-search-active")
      this.savedState = null
      this.filterActive = false
    }

    this.inputTarget.setAttribute("aria-expanded", "false")
  }

  // Chevrons stay in sync WITHOUT duplicating the collapse controller's
  // icon-swap logic: the class is set here (the event may miss a
  // not-yet-connected controller) and the event re-runs the controller's
  // own setCollapsed — the same mechanism sidebar_state_controller uses.
  setCollapsed(element, collapsed) {
    element.classList.toggle("collapsed", collapsed)
    element.dispatchEvent(new CustomEvent("sidebar-state:collapse", { detail: { collapsed } }))
  }

  moveActive(direction) {
    if (!this.filterActive) return
    const links = this.visibleLinks()
    if (links.length === 0) return

    const currentIndex = this.activeId === null
      ? -1
      : links.findIndex((link) => link.id === `note-link-${this.activeId}`)

    const index = currentIndex === -1
      ? (direction === "down" ? 0 : links.length - 1)
      : (currentIndex + (direction === "down" ? 1 : -1) + links.length) % links.length

    this.activateLink(links[index])
  }

  // Enter opens the active match — the first one when nothing is active
  // yet; nothing when there are no matches (the input is not in a form).
  openActive() {
    const links = this.visibleLinks()
    if (links.length === 0) return

    const active = this.activeId === null
      ? null
      : links.find((link) => link.id === `note-link-${this.activeId}`)

    ;(active ?? links[0]).click()
  }

  activateLink(link) {
    this.resetActive()
    const row = link.closest("li.note")
    this.activeId = row ? row.dataset.noteId : null
    link.classList.add("search-result--active")
    link.setAttribute("data-search-active-link", "true")
    this.inputTarget.setAttribute("aria-activedescendant", link.id)
    // block: "nearest" scrolls the row into view inside its section only;
    // the shell is a fixed 100dvh grid, so the document never scrolls.
    link.scrollIntoView({ block: "nearest" })
  }

  resetActive() {
    const id = this.inputTarget.getAttribute("aria-activedescendant")
    this.activeId = null
    this.inputTarget.removeAttribute("aria-activedescendant")
    if (!id) return

    const link = document.getElementById(id)
    if (link) {
      link.classList.remove("search-result--active")
      link.removeAttribute("data-search-active-link")
    }
  }

  // T12/S15 storage: the user id comes from the sidebar <aside>'s
  // data-sidebar-state-user-id-value. Without a sidebar ancestor (or the
  // data value) there is no key and persistence is simply off. Every
  // access is wrapped in try/catch so blocked storage (private mode,
  // quota) never breaks the page — same pattern as the sidebar state.
  get termKey() {
    const sidebar = this.sidebarElement
    const userId = sidebar && sidebar.dataset.sidebarStateUserIdValue
    return userId ? `${TERM_STORAGE_PREFIX}.${userId}` : null
  }

  saveTerm(term) {
    const key = this.termKey
    if (!key) return
    try {
      sessionStorage.setItem(key, term)
    } catch {
      // Blocked storage must never break the page.
    }
  }

  clearStoredTerm() {
    const key = this.termKey
    if (!key) return
    try {
      sessionStorage.removeItem(key)
    } catch {
      // Blocked storage must never break the page.
    }
  }

  readStoredTerm() {
    const key = this.termKey
    if (!key) return ""
    try {
      return sessionStorage.getItem(key) || ""
    } catch {
      return ""
    }
  }
}
