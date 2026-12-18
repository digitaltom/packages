import { Controller } from "@hotwired/stimulus"

// Marks the clicked link in a list as the current one. The list itself does
// not reload when the link loads its target frame.
export default class extends Controller {
  pick({ currentTarget }) {
    this.element.querySelectorAll("[aria-current]").forEach((link) => link.removeAttribute("aria-current"))
    currentTarget.setAttribute("aria-current", "true")
  }
}
