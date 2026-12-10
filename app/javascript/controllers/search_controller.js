// Sidebar note search (notes-sidebar-improvements T7/S7 + T7b/S7b).
//
// Debounces the search input (~250 ms) and, for queries of 2+ characters,
// sets the "search-results" Turbo Frame's `src` to GET /search?q=... so
// Turbo fetches the results into the panel (server-side matching, see
// SearchesController/Note.matching). Queries shorter than 2 characters
// (and Escape) clear the input and the results instead — no fetch.
//
// T7b/S7b: the embedded macOS web view delivers arrow keys as private-use
// TEXT (U+F700 up, U+F701 down, U+F702/F703 left/right), so every input
// event strips non-text characters (Unicode classes Cc/Cf/Co/Cs/Cn) from
// the value first; U+F700/U+F701 act as ArrowUp/ArrowDown navigation
// before being dropped. Results are an accessible listbox (input is a
// combobox): ArrowUp/ArrowDown move the active option (wrapping), Enter
// opens the active one — or the first when nothing is active. The active
// state resets when results change and when the input is cleared.
// Clicking a result stays a normal full-page link visit.
import { Controller } from "@hotwired/stimulus"

// Non-text Unicode classes: control (Cc), format (Cf), private-use (Co —
// includes the macOS function keys U+F700..U+F8FF), surrogate (Cs) and
// unassigned (Cn). Letters, digits, spaces, punctuation, accents and
// emoji are all outside these classes and preserved.
const NON_TEXT = /[\p{Cc}\p{Cf}\p{Co}\p{Cs}\p{Cn}]/u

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
  static targets = ["input", "frame", "panel"]
  static values = { url: String, minLength: { type: Number, default: 2 }, debounceMs: { type: Number, default: 250 } }

  connect() {
    this.debounceTimeout = null
    this.lastQuery = ""
    this.activeIndex = null
    this.onFrameLoad = () => this.onFrameLoaded()
    this.onKeydown = (event) => this.handleKeydown(event)
    this.frameTarget.addEventListener("turbo:frame-load", this.onFrameLoad)
    this.inputTarget.addEventListener("keydown", this.onKeydown)
  }

  disconnect() {
    clearTimeout(this.debounceTimeout)
    this.frameTarget.removeEventListener("turbo:frame-load", this.onFrameLoad)
    this.inputTarget.removeEventListener("keydown", this.onKeydown)
  }

  input() {
    const input = this.inputTarget
    const raw = input.value
    const caret = input.selectionStart ?? raw.length
    const { value, removedBeforeCaret, navigations } = sanitize(raw, caret)

    if (value === raw) {
      this.scheduleQuery(value)
      return
    }

    // Non-text characters were stripped: rewrite the value keeping the
    // caret sensible (no jump to the end when editing mid-text)...
    input.value = value
    const nextCaret = Math.max(0, caret - removedBeforeCaret)
    input.setSelectionRange(nextCaret, nextCaret)

    // ...treat each macOS function key as a navigation keypress...
    navigations.forEach((direction) => this.moveActive(direction))

    // ...and only re-query when the results on screen do not already
    // reflect the sanitized value (an arrow key appended to a clean query
    // must navigate the existing results, not refetch them).
    if (value.trim() === this.lastQuery) return

    this.scheduleQuery(value)
  }

  // Escape clears the input and the results (spec decision L14) — drop the
  // pending debounce and the frame's contents, then hide the panel.
  clear() {
    clearTimeout(this.debounceTimeout)
    this.inputTarget.value = ""
    this.clearResults()
  }

  handleKeydown(event) {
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
      this.clearResults()
      return
    }

    this.debounceTimeout = setTimeout(() => this.search(query), this.debounceMsValue)
  }

  options() {
    return this.frameTarget.querySelectorAll('[role="option"]')
  }

  moveActive(direction) {
    const options = this.options()
    if (options.length === 0) return

    const index = this.activeIndex === null
      ? (direction === "down" ? 0 : options.length - 1)
      : (this.activeIndex + (direction === "down" ? 1 : -1) + options.length) % options.length

    this.activate(options, index)
  }

  // Enter opens the active result — the first one when nothing is active
  // yet; nothing when there are no results (the input is not in a form,
  // so nothing can submit).
  openActive() {
    const options = this.options()
    if (options.length === 0) return

    options[this.activeIndex ?? 0].click()
  }

  activate(options, index) {
    const previous = options[this.activeIndex]
    if (previous) {
      previous.classList.remove("search-result--active")
      previous.setAttribute("aria-selected", "false")
    }

    this.applyActive(options, index)
  }

  applyActive(options, index) {
    const option = options[index]
    this.activeIndex = index
    option.classList.add("search-result--active")
    option.setAttribute("aria-selected", "true")
    this.inputTarget.setAttribute("aria-activedescendant", option.id)
    option.scrollIntoView({ block: "nearest" })
  }

  // New results (turbo:frame-load) reset the active option; the server
  // renders every option with aria-selected="false". Turbo fires
  // frame-load ~50ms AFTER swapping the frame's HTML (it renders, then
  // notifies), so a selection made in between — e.g. the macOS web view
  // delivering an arrow key right as the results finish loading — must
  // survive its own load event: re-apply it when the active note is still
  // listed, reset only when the result set actually changed.
  onFrameLoaded() {
    const options = [...this.options()]
    // Never skip this when the result set is unchanged: a refetch that
    // returns the same notes still swaps in FRESH option elements (rendered
    // unselected), so the selection has to be re-applied by id every time.
    // applyActive is idempotent, which also keeps a selection made between
    // the swap and this event.
    const activeId = this.inputTarget.getAttribute("aria-activedescendant")
    if (!activeId) return

    const index = options.findIndex((option) => option.id === activeId)
    if (index === -1) {
      this.resetActive()
    } else {
      this.applyActive(options, index)
    }
  }

  resetActive() {
    this.activeIndex = null
    this.inputTarget.removeAttribute("aria-activedescendant")
    this.options().forEach((option) => {
      option.classList.remove("search-result--active")
      option.setAttribute("aria-selected", "false")
    })
  }

  search(query) {
    this.lastQuery = query
    this.panelTarget.hidden = false
    this.inputTarget.setAttribute("aria-expanded", "true")
    // Assigning an identical `src` still fires the frame's attribute
    // callback and makes Turbo REFETCH — which would reload the results
    // (and reset the active option) after every arrow-key input event.
    // Only navigate the frame when the URL actually changes.
    const url = `${this.urlValue}?q=${encodeURIComponent(query)}`
    if (this.frameTarget.getAttribute("src") !== url) this.frameTarget.src = url
  }

  clearResults() {
    clearTimeout(this.debounceTimeout)
    this.lastQuery = ""
    this.frameTarget.removeAttribute("src")
    this.frameTarget.innerHTML = ""
    this.resetActive()
    this.panelTarget.hidden = true
    this.inputTarget.setAttribute("aria-expanded", "false")
  }
}
