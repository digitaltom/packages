import { Controller } from "@hotwired/stimulus"

// Copies the text of the source target to the clipboard and shows a check
// mark on the button. Where the browser does not allow it, such as on a page
// without HTTPS, it selects the text so that the user can copy it.
export default class extends Controller {
  static targets = ["source", "button"]

  async copy() {
    try {
      await navigator.clipboard.writeText(this.sourceTarget.textContent)
      this.show("copied", "Copied")
    } catch {
      getSelection().selectAllChildren(this.sourceTarget)
      this.show("selected", "Press Ctrl+C")
    }
  }

  // Sets the state that the CSS shows, and the label for the tooltip and screen readers, for 2 seconds.
  show(state, label) {
    this.label(label)
    this.buttonTarget.dataset.state = state
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => {
      delete this.buttonTarget.dataset.state
      this.label("Copy")
    }, 2000)
  }

  label(text) {
    this.buttonTarget.title = text
    this.buttonTarget.setAttribute("aria-label", text)
  }

  disconnect() {
    clearTimeout(this.timeout)
  }
}
