import { Controller } from "@hotwired/stimulus"

// T9/S11 (odd/tasks/notes-sidebar-improvements.md): a note click is a Turbo
// Drive visit that swaps the whole body, so the server re-renders the
// sidebar from scratch — section scrollTops reset to 0, manually expanded
// folders collapse again (only the open note's folder is rendered open) and
// a collapsed section re-expands. This controller persists that client-side
// state in sessionStorage (one JSON key per user) and restores it on every
// connect, i.e. after every Turbo render and on full page loads, then makes
// sure the open note/board row (aria-current="page", S9) is visible inside
// its section.
//
// State is READ FROM THE DOM at save time (turbo:before-visit / pagehide),
// not tracked click by click. It is keyed per user so a second account on
// the same browser never inherits the first one's sidebar state.
const STORAGE_PREFIX = 'dtl.sidebar.v1'
const SECTION_NAMES = ["notas", "tableros"]

export default class extends Controller {
  static values = { userId: Number }

  connect() {
    this.save = this.save.bind(this)
    this.forgetSnapshots = this.forgetSnapshots.bind(this)
    document.addEventListener("turbo:before-visit", this.save)
    document.addEventListener("turbo:before-stream-render", this.forgetSnapshots)
    window.addEventListener("pagehide", this.save)
    this.restore()
  }

  disconnect() {
    document.removeEventListener("turbo:before-visit", this.save)
    document.removeEventListener("turbo:before-stream-render", this.forgetSnapshots)
    window.removeEventListener("pagehide", this.save)
  }

  // A stream that changes the sidebar (a rename, a new or deleted row) leaves
  // Turbo's cached pages behind: browser Back and Forward must ask the server
  // again (odd/tasks/data-loss-audit.md H1). What was typed in a composer of a
  // dropped page is put back by composer_controller.js.
  forgetSnapshots(event) {
    if (event.detail.newStream.targetElements.some((target) => this.element.contains(target))) {
      window.Turbo.cache.clear()
    }
  }

  save() {
    // T10/S12: while the search filter is active the DOM shows the FILTERED
    // tree — folders force-opened by the search, NOTAS scrolled to the top —
    // so persisting it would corrupt the remembered state. Skip the save:
    // the last non-filtered state is kept (the search controller removes
    // the marker when the filter is cleared). T12/S15: a note click while
    // filtering keeps the filter (the term is persisted in sessionStorage
    // and re-applied by the search controller on connect), so the saved
    // pre-search state is what gets restored underneath the filter.
    if (this.element.dataset.searchActive === 'true') return

    const state = { scroll: {}, expandedFolders: [], collapsedSections: [] }

    for (const name of SECTION_NAMES) {
      const section = this.section(name)
      if (!section) continue
      state.scroll[name] = section.scrollTop
      if (section.classList.contains("collapsed")) state.collapsedSections.push(name)
    }

    this.folderElements().forEach((folder) => {
      if (!folder.classList.contains("collapsed")) state.expandedFolders.push(folder.id)
    })

    this.write(state)
  }

  restore() {
    const state = this.read()
    if (!state) return

    // Folders first: re-opening them grows the section's scrollHeight, so
    // the remembered scrollTop must be applied afterwards. Only re-open:
    // the server keeps the open note's folder expanded (S5 rule) and that
    // server state always wins; folders that no longer exist don't match.
    const expanded = state.expandedFolders || []
    expanded.forEach((id) => {
      const folder = this.element.querySelector(`li.folder[id="${CSS.escape(id)}"]`)
      if (folder && folder.classList.contains("collapsed")) this.applyCollapsed(folder, false)
    })

    for (const name of SECTION_NAMES) {
      const section = this.section(name)
      if (!section) continue
      if ((state.collapsedSections || []).includes(name)) this.applyCollapsed(section, true)
      if (state.scroll && typeof state.scroll[name] === "number") section.scrollTop = state.scroll[name]
    }

    this.scrollCurrentRowIntoView()
  }

  // Sets the collapsed state and keeps the collapse controller's chevron
  // targets in sync without duplicating its icon-swap logic: the class is
  // set here (event may miss a not-yet-connected controller) and the
  // collapse controller listens for this event to re-run its own sync — its
  // connect() also syncs from the class, so no controller ordering matters.
  applyCollapsed(element, collapsed) {
    element.classList.toggle("collapsed", collapsed)
    element.dispatchEvent(new CustomEvent("sidebar-state:collapse", { detail: { collapsed } }))
  }

  // The open note/board row must sit inside its section's visible area —
  // after a deep link or a click near the bottom of a long list the
  // restored scroll alone may not include it. block: "nearest" scrolls only
  // when the row is out of view; the shell is a fixed 100dvh grid, so the
  // scroll lands in the section itself and never moves the document.
  scrollCurrentRowIntoView() {
    const current = this.element.querySelector('a[aria-current="page"]')
    const section = current && current.closest(".sidebar-section")
    if (!current || !section) return

    const row = current.getBoundingClientRect()
    const box = section.getBoundingClientRect()
    if (row.top < box.top || row.bottom > box.bottom) {
      current.scrollIntoView({ block: "nearest", behavior: "instant" })
    }
  }

  folderElements() {
    // The hidden inline-create row is also an `li.folder`, but not a real folder.
    return Array.from(this.element.querySelectorAll("li.folder[id]:not(.folder--inline-form)"))
  }

  section(name) {
    return this.element.querySelector(`.sidebar-section.${name}`)
  }

  get storageKey() {
    return `${STORAGE_PREFIX}.${this.userIdValue}`
  }

  write(state) {
    try {
      sessionStorage.setItem(this.storageKey, JSON.stringify(state))
    } catch {
      // Blocked storage (private mode, quota) must never break the page.
    }
  }

  read() {
    try {
      return JSON.parse(sessionStorage.getItem(this.storageKey))
    } catch {
      return null
    }
  }
}
