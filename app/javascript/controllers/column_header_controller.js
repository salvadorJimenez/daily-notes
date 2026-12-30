import { Controller } from "@hotwired/stimulus"

// A column rename renders only the header again (columns/_header.html.erb), so
// that the cards and what is half-typed in them stay. What follows the column's
// name, the header's rule and the muted cards of "Done", is applied from here.
export default class extends Controller {
  static values = { rule: String, muted: Boolean }

  connect() {
    const column = this.element.closest(".column")
    column.dataset.columnRule = this.ruleValue
    const list = column.querySelector('[data-sortable-target="list"]')
    if (!list) return

    list.dataset.mutedColumn = this.mutedValue
    for (const card of list.children) card.dataset.muted = this.mutedValue
  }
}
