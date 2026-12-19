import { Controller } from "@hotwired/stimulus"

// Submits the search form while the user types, after a short pause.
export default class extends Controller {
  static targets = ["query"]

  submit() {
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.element.requestSubmit(), 150)
  }

  // Empties the search field and searches again at once.
  clear() {
    clearTimeout(this.timeout)
    this.queryTarget.value = ""
    this.queryTarget.focus()
    this.element.requestSubmit()
  }

  disconnect() {
    clearTimeout(this.timeout)
  }
}
