import { Controller } from "@hotwired/stimulus"

// Toggles `.collapsed` on the controller's own element and swaps its
// chevron-down/chevron-right icon targets — same "two-icon-swap via hidden
// class" pattern as theme_controller.js's sun/moon toggle. Used both on the
// sidebar's NOTAS/TABLEROS section headers and on individual Folder rows.
//
// The sidebar-middle grid reacts to `.collapsed` on its own via CSS
// `:has()` (see app/assets/stylesheets/sidebar.css) — this controller does
// no height math (design.md decision #4).
export default class extends Controller {
  static targets = ["chevronDown", "chevronRight"]

  connect() {
    // T4/S5: the server now renders the current note's folder expanded
    // (`collapsed` omitted server-side), so sync the chevron targets
    // against the rendered class on every connect — after each full page
    // visit the rendered state and the two icons always agree.
    this.syncChevron()

    // T9/S11: sidebar_state_controller re-applies remembered collapsed state
    // (sections and folders). It sets the class itself — so the state still
    // lands if this listener is not attached yet — and dispatches this
    // event so THIS controller keeps the chevron swap logic in one place;
    // the connect() sync above heals the icons in the other ordering.
    this.onStateApply = (event) => this.setCollapsed(event.detail.collapsed)
    this.element.addEventListener("sidebar-state:collapse", this.onStateApply)
  }

  disconnect() {
    this.element.removeEventListener("sidebar-state:collapse", this.onStateApply)
  }

  // A folder rename renders the row's chevrons again (FoldersController#update).
  chevronDownTargetConnected() {
    this.syncChevron()
  }

  chevronRightTargetConnected() {
    this.syncChevron()
  }

  toggle() {
    this.element.classList.toggle("collapsed")
    this.syncChevron()
  }

  // Public API for sidebar_state_controller (T9/S11): set the collapsed
  // state through this controller so the chevron swap logic stays here.
  setCollapsed(collapsed) {
    this.element.classList.toggle("collapsed", collapsed)
    this.syncChevron()
  }

  syncChevron() {
    const collapsed = this.element.classList.contains("collapsed")

    if (this.hasChevronDownTarget) this.chevronDownTarget.classList.toggle("hidden", collapsed)
    if (this.hasChevronRightTarget) this.chevronRightTarget.classList.toggle("hidden", !collapsed)
  }
}
