import { Controller } from "@hotwired/stimulus"

// The "Configuración" modal (boards-redesign B14, S17,
// shared/_settings_dialog): opens the native <dialog> from the sidebar's
// settings button, closes it (Listo, ×, a backdrop click; Esc is native) and
// gives the focus back, and drives its tabs (one tab stop, arrows, Home and
// End, selection follows focus). The settings themselves belong to the
// `settings` and `theme` controllers.
export default class extends Controller {
  static targets = ["trigger", "dialog", "tablist", "tab", "panel"]

  connect() {
    // Turbo's snapshot must hold a closed dialog: Back never restores it open.
    this.close = this.close.bind(this)
    document.addEventListener("turbo:before-cache", this.close)

    // The sections sit on top on narrow screens (settings.css, same width).
    this.narrow = window.matchMedia("(max-width: 640px)")
    this.orient = this.orient.bind(this)
    this.narrow.addEventListener("change", this.orient)
    this.orient()
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.close)
    this.narrow.removeEventListener("change", this.orient)
  }

  orient() {
    this.tablistTarget.setAttribute("aria-orientation", this.narrow.matches ? "horizontal" : "vertical")
  }

  open() {
    this.dialogTarget.showModal()
    this.tabTargets.find((tab) => tab.getAttribute("aria-selected") === "true").focus()
  }

  close() {
    if (this.dialogTarget.open) this.dialogTarget.close()
  }

  // Safari does not focus a clicked button, so the browser alone would not
  // bring the focus back to it.
  closed() {
    this.triggerTarget.focus()
  }

  // A backdrop click targets the <dialog> itself. The press must start there
  // too: a selection dragged out of the dialog also ends in a click on it.
  pressed(event) {
    this.pressedOutside = this.outside(event)
  }

  clicked(event) {
    if (this.pressedOutside && this.outside(event)) this.close()
    this.pressedOutside = false
  }

  outside(event) {
    if (event.target !== this.dialogTarget) return false

    const { left, right, top, bottom } = this.dialogTarget.getBoundingClientRect()
    return event.clientX < left || event.clientX > right || event.clientY < top || event.clientY > bottom
  }

  select(event) {
    this.show(event.currentTarget)
  }

  navigate(event) {
    const tabs = this.tabTargets
    const index = tabs.indexOf(event.target)
    const next = {
      ArrowDown: index + 1,
      ArrowRight: index + 1,
      ArrowUp: index - 1,
      ArrowLeft: index - 1,
      Home: 0,
      End: tabs.length - 1
    }[event.key]
    if (index < 0 || next === undefined) return

    event.preventDefault()
    const tab = tabs[(next + tabs.length) % tabs.length]
    this.show(tab)
    tab.focus()
  }

  show(selected) {
    this.tabTargets.forEach((tab) => {
      tab.setAttribute("aria-selected", String(tab === selected))
      tab.tabIndex = tab === selected ? 0 : -1
    })
    this.panelTargets.forEach((panel) => {
      const hidden = panel.id !== selected.getAttribute("aria-controls")
      // A newly shown section starts from its top.
      if (panel.hidden && !hidden) panel.parentElement.scrollTop = 0
      panel.hidden = hidden
    })
  }
}
