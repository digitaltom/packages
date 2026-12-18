import { Controller } from "@hotwired/stimulus"

// Copies the text of the source target to the clipboard and says so on the
// button. Where the browser does not allow it, such as on a page without
// HTTPS, it selects the text so that the user can copy it.
export default class extends Controller {
  static targets = ["source", "button"]

  async copy() {
    try {
      await navigator.clipboard.writeText(this.sourceTarget.textContent)
      this.show("Copied")
    } catch {
      getSelection().selectAllChildren(this.sourceTarget)
      this.show("Press Ctrl+C")
    }
  }

  show(label) {
    this.buttonTarget.textContent = label
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => { this.buttonTarget.textContent = "Copy" }, 2000)
  }

  disconnect() {
    clearTimeout(this.timeout)
  }
}
