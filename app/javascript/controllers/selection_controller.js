import { Controller } from "@hotwired/stimulus"

// The tablet breakpoint of application.css: below it, the search results stack.
const stacked = window.matchMedia("(width < 1024px)")

// Marks the clicked link in a list as the current one. The list itself does
// not reload when the link loads its target frame. While the results stack,
// the detail pane (the frame with the id "package") moves into the item of the
// current link, so that it shows directly below it.
export default class extends Controller {
  connect() {
    this.place = this.place.bind(this)
    stacked.addEventListener("change", this.place)
    this.place()
  }

  disconnect() {
    stacked.removeEventListener("change", this.place)
  }

  // Runs before Turbo loads the frame, so the frame loads at its new place.
  pick({ currentTarget }) {
    this.element.querySelectorAll("[aria-current]").forEach((link) => link.removeAttribute("aria-current"))
    currentTarget.setAttribute("aria-current", "true")
    this.place()
  }

  place() {
    const detail = document.getElementById("package")
    const item = this.element.querySelector("[aria-current]")?.closest("li")
    if (!detail) return

    if (stacked.matches && item) item.append(detail)
    else this.element.closest(".split")?.append(detail)
  }
}
