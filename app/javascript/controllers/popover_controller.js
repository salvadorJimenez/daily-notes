import { Controller } from "@hotwired/stimulus"

// Generic dropdown/menu popover: toggles a hidden panel open/closed on the
// trigger's click, closes on outside click or Escape, and FOLLOWS its
// trigger on scroll (any container, capture phase) and window resize.
// Reused for the row Context Menu (WU5) and every other small popover —
// no menu-specific logic lives here, only open/close state and fixed
// positioning (design.md decision #7: reusable `popover`, no modal infra).
//
// T13/S16 (notes-sidebar-improvements): the panel is positioned with
// `position: fixed` computed from the trigger's rect on every open, so it
// escapes EVERY overflow/scroll container — e.g. `.sidebar-section`'s
// `overflow-y: auto` that used to clip the row menu near the bottom of the
// scrolled list, and the board view's horizontally scrolling `.board-view`.
// Default placement is below the trigger with the right edges aligned;
// the panel flips above the trigger when it would not fit below the
// viewport, and is clamped so it never leaves the viewport. Every inline
// style set here is reset on close/disconnect, so the shared CSS geometry
// survives and a Turbo body swap never leaves a stale open panel behind.
//
// Scroll/resize (parent decision, option "FOLLOW"): scrolling any container
// or resizing the window REPOSITIONS the panel around its trigger (one
// reposition per animation frame) instead of closing it — the panel stays
// glued to its trigger exactly like the CSS anchor positioning it replaced.
// It closes only when the whole trigger leaves the intersection of its
// scrollable ancestors' visible areas and the viewport (the row scrolled
// away), so the panel never floats over unrelated content. Scrolling inside
// a tall panel itself is ignored. Chromium's click/focus machinery scrolls
// ancestors a few px even for elements inside a fixed panel — repositioning
// absorbs that (closing there used to kill option clicks mid-flight).

const VIEWPORT_MARGIN = 8
const GAP = 4

export default class extends Controller {
  static targets = ["panel"]

  connect() {
    this.boundClose = this.closeOnOutsideClick.bind(this)
    this.boundEscape = this.closeOnEscape.bind(this)
    this.boundFollow = this.followTrigger.bind(this)
    this.repositionFrame = null
  }

  toggle() {
    if (this.panelTarget.hidden) {
      this.open()
    } else {
      this.close()
    }
  }

  open() {
    this.panelTarget.hidden = false
    this.trigger = this.element.querySelector(":scope > button") || this.element
    this.positionPanel()
    document.addEventListener("click", this.boundClose)
    document.addEventListener("keydown", this.boundEscape)
    // Capture phase: `scroll` does not bubble, so a descendant container
    // (the sidebar sections, the board view, the main panel) must be
    // caught on the way down.
    document.addEventListener("scroll", this.boundFollow, { capture: true })
    window.addEventListener("resize", this.boundFollow)
  }

  close() {
    this.panelTarget.hidden = true
    this.resetPanelStyles()
    if (this.repositionFrame) {
      cancelAnimationFrame(this.repositionFrame)
      this.repositionFrame = null
    }
    document.removeEventListener("click", this.boundClose)
    document.removeEventListener("keydown", this.boundEscape)
    document.removeEventListener("scroll", this.boundFollow, { capture: true })
    window.removeEventListener("resize", this.boundFollow)
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) this.close()
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.close()
  }

  // The panel's content changed size (the settings menu shows the warm
  // theme's intensity): measure it again and put it back in place.
  reposition() {
    if (this.panelTarget.hidden) return

    this.panelTarget.style.removeProperty("max-height")
    this.panelTarget.style.removeProperty("overflow-y")
    this.repositionPanel()
  }

  // Scroll/resize response: reposition the panel around its trigger (rAF
  // throttled) unless the trigger is fully out of view — then close.
  followTrigger(event) {
    if (event.type === "scroll" && event.target === this.panelTarget) return
    if (!this.triggerVisible()) {
      this.close()
      return
    }
    if (this.repositionFrame) return
    this.repositionFrame = requestAnimationFrame(() => {
      this.repositionFrame = null
      if (this.panelTarget.hidden) return
      this.repositionPanel()
    })
  }

  // The whole trigger must still intersect the visible client rect of every
  // scrollable ancestor (overflow auto/scroll/hidden, up to the document)
  // AND the viewport; a partially visible trigger keeps the panel open.
  triggerVisible() {
    let rect = this.trigger.getBoundingClientRect()
    for (
      let ancestor = this.trigger.parentElement;
      ancestor && ancestor !== document.documentElement;
      ancestor = ancestor.parentElement
    ) {
      const style = window.getComputedStyle(ancestor)
      if (["auto", "scroll", "hidden"].includes(style.overflowY) ||
          ["auto", "scroll", "hidden"].includes(style.overflowX)) {
        const visible = ancestor.getBoundingClientRect()
        rect = intersect(rect, visible)
        if (!rect) return false
      }
    }
    return !!intersect(rect, {
      top: 0, left: 0,
      bottom: window.innerHeight, right: window.innerWidth
    })
  }

  // Fixed coordinates from the trigger's viewport rect, measured while the
  // panel is un-hidden but `visibility: hidden` so it can never flash at
  // the wrong place before the coordinates are applied.
  positionPanel() {
    this.panelTarget.style.visibility = "hidden"
    this.measureAndPlace()
  }

  // Reposition while already visible (scroll/resize follow): the panel size
  // does not change, so measuring without the visibility toggle cannot flash.
  repositionPanel() {
    this.measureAndPlace()
  }

  measureAndPlace() {
    const panel = this.panelTarget
    const rect = this.trigger.getBoundingClientRect()
    const width = panel.offsetWidth
    const height = panel.offsetHeight

    // Below the trigger by default, flipped above it when it would not fit
    // inside the viewport (bottom edge, 8px margin); vertically clamped so
    // a viewport shorter than the panel still keeps the top visible.
    let top = rect.bottom + GAP
    if (top + height > window.innerHeight - VIEWPORT_MARGIN) top = rect.top - height
    top = Math.max(top, VIEWPORT_MARGIN)

    // Right edge aligned with the trigger's right edge, clamped horizontally.
    const left = Math.min(
      Math.max(rect.right - width, VIEWPORT_MARGIN),
      window.innerWidth - VIEWPORT_MARGIN - width
    )

    Object.assign(panel.style, {
      position: "fixed",
      top: `${top}px`,
      left: `${left}px`,
      // The shared stylesheet pins the panel to its positioning parent with
      // `right: 0` (and `top: 100%`) — with position: fixed that would pin
      // the panel to the VIEWPORT and stretch it across the screen.
      right: "auto",
      bottom: "auto",
      margin: "0",
      visibility: "",
      // Above the sidebar sticky bars (z-index 3) and the row menus' own
      // base (2), below the flash stack (20).
      zIndex: "10"
    })
    if (height > window.innerHeight - VIEWPORT_MARGIN * 2) {
      panel.style.maxHeight = `${window.innerHeight - VIEWPORT_MARGIN * 2}px`
      panel.style.overflowY = "auto"
    }
  }

  resetPanelStyles() {
    for (const property of [
      "position", "top", "left", "right", "bottom",
      "visibility", "z-index", "max-height", "overflow-y", "margin"
    ]) {
      this.panelTarget.style.removeProperty(property)
    }
  }

  disconnect() {
    this.close()
  }
}

// Inclusive intersection of two {top, left, bottom, right} rects — null when
// they do not overlap (or a degenerate zero-area overlap counts as none).
function intersect(a, b) {
  const top = Math.max(a.top, b.top)
  const left = Math.max(a.left, b.left)
  const bottom = Math.min(a.bottom, b.bottom)
  const right = Math.min(a.right, b.right)
  if (bottom <= top || right <= left) return null
  return { top, left, bottom, right }
}
