import { Controller } from "@hotwired/stimulus"

// V4/S4 (odd/tasks/visual-improvements.md): the app sidebar gets a drag
// handle on its right edge. Dragging it (trusted Pointer Events, with
// pointer capture so the drag keeps tracking past the handle) resizes the
// sidebar between:
//   - a MINIMUM: today's 260px default, clamped down to 25% of the viewport
//     on narrow windows ("otherwise the minimum is whatever fits") so min
//     NEVER exceeds max;
//   - a MAXIMUM: 25% of the current viewport width (owner request: "no
//     pasando mas de el 25 % de el ancho de la pantalla").
// The effective width is always clamped into [min, max] — including live
// when the browser window is resized (a narrow window shrinks the sidebar
// automatically). It is also keyboard accessible: the handle is a focusable
// `role="separator"` (aria-orientation="vertical", aria-valuemin/max/now)
// where ArrowLeft/ArrowRight resize in steps and Home/End jump to the
// min/max. Double-click resets to the default width.
//
// The chosen width is remembered per user in localStorage (no DB migration)
// and re-applied on every render: a Turbo Drive visit swaps the whole body,
// so connect() re-clamps and re-applies it. Full page loads apply it even
// earlier — the layout head runs a small pre-paint inline script with the
// SAME storage key and clamp math (kept in sync by hand; both sides are
// pinned by spec/system/sidebar_resize_spec.rb), so the CSS custom property
// `--sidebar-width` is set before first paint and the sidebar never jumps.
//
// Width limits here and in the pre-paint script (layouts/application.html.erb):
const DEFAULT_WIDTH = 260
const MAX_VIEWPORT_RATIO = 0.25
const KEYBOARD_STEP = 32
// Same per-user key discipline as sidebar_state_controller.js: a second
// account on the same browser never inherits the first one's width.
const STORAGE_PREFIX = 'dtl.sidebar.width.v1'

export default class extends Controller {
  static values = { userId: Number }

  connect() {
    this.dragging = false
    this.onWindowResize = this.reclamp.bind(this)
    window.addEventListener("resize", this.onWindowResize)
    this.apply(this.read() ?? DEFAULT_WIDTH, { save: false })
  }

  disconnect() {
    window.removeEventListener("resize", this.onWindowResize)
    this.endDrag()
  }

  // --- Pointer drag ------------------------------------------------------

  startDrag(event) {
    if (this.dragging || event.button !== 0) return
    event.preventDefault()
    this.dragging = true
    // Capture the pointer: moves outside the 6px handle keep driving the
    // drag (a real cursor wanders off the handle immediately).
    this.element.setPointerCapture(event.pointerId)
    document.body.classList.add("sidebar-resizing")
    this.element.classList.add("sidebar-resize-handle--dragging")
  }

  moveDrag(event) {
    if (!this.dragging) return
    const sidebarLeft = this.sidebar.getBoundingClientRect().left
    this.apply(event.clientX - sidebarLeft, { save: false })
  }

  endDrag() {
    if (!this.dragging) return
    this.dragging = false
    document.body.classList.remove("sidebar-resizing")
    this.element.classList.remove("sidebar-resize-handle--dragging")
    // width is already clamped by apply(); persist the final choice.
    this.save(this.currentWidth)
  }

  // Double-click resets to the default width (the stored choice is dropped,
  // not overwritten, so it stays "default" on every future load too).
  reset(event) {
    event.preventDefault()
    try { localStorage.removeItem(this.storageKey) } catch { /* blocked storage must never break the page */ }
    this.apply(DEFAULT_WIDTH, { save: false })
  }

  // --- Keyboard ----------------------------------------------------------

  keyResize(event) {
    const current = this.currentWidth
    const { min, max } = this.bounds()

    let target = null
    if (event.key === "ArrowRight") target = current + KEYBOARD_STEP
    if (event.key === "ArrowLeft") target = current - KEYBOARD_STEP
    if (event.key === "Home") target = min
    if (event.key === "End") target = max
    if (target === null) return

    event.preventDefault()
    this.apply(target, { save: true })
  }

  // --- Width plumbing ----------------------------------------------------

  // Clamps `wanted` into [min, max] and applies it: the CSS custom property
  // (shared with the pre-paint script) plus the separator's live ARIA values.
  // `save: false` during a drag/resize so a clamped-overwrite never destroys
  // the user's remembered width (a narrow window must shrink the sidebar
  // without forgetting the width they chose on a wide one).
  apply(wanted, { save }) {
    const { min, max } = this.bounds()
    const width = Math.round(Math.min(Math.max(wanted, min), max))
    document.documentElement.style.setProperty("--sidebar-width", `${width}px`)
    this.element.setAttribute("aria-valuemin", String(Math.round(min)))
    this.element.setAttribute("aria-valuemax", String(Math.round(max)))
    this.element.setAttribute("aria-valuenow", String(width))
    if (save) this.save(width)
  }

  // min = min(DEFAULT_WIDTH, 25% of the viewport) — on a very narrow window
  // the minimum shrinks to whatever fits, so min <= max always holds.
  bounds() {
    const max = Math.floor(window.innerWidth * MAX_VIEWPORT_RATIO)
    return { min: Math.min(DEFAULT_WIDTH, max), max }
  }

  get currentWidth() {
    return Math.round(this.sidebar.getBoundingClientRect().width)
  }

  reclamp() {
    this.apply(this.read() ?? DEFAULT_WIDTH, { save: false })
  }

  get sidebar() {
    return document.getElementById("app-sidebar")
  }

  get storageKey() {
    return `${STORAGE_PREFIX}.${this.userIdValue}`
  }

  save(width) {
    try {
      localStorage.setItem(this.storageKey, String(width))
    } catch {
      // Blocked storage (private mode, quota) must never break the page.
    }
  }

  read() {
    try {
      const width = Number(localStorage.getItem(this.storageKey))
      return Number.isFinite(width) && width > 0 ? width : null
    } catch {
      return null
    }
  }
}
