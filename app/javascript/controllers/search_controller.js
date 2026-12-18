import { Controller } from "@hotwired/stimulus"

// Submits the search form while the user types, after a short pause.
export default class extends Controller {
  submit() {
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.element.requestSubmit(), 250)
  }

  disconnect() {
    clearTimeout(this.timeout)
  }
}
