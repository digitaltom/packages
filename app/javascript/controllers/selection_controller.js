import { Controller } from "@hotwired/stimulus"

// The tablet breakpoint of application.css: below it, the search results stack.
const stacked = window.matchMedia("(width < 1024px)")
const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)")

// Marks the clicked link in a list as the current one. The list itself does
// not reload when the link loads its target frame. While the results stack,
// the detail pane (the frame with the id "package") moves into the item of the
// current link, so that it shows directly below it. Side by side, a click
// scrolls up to the pane if its top is above the window.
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
    const detail = document.getElementById("package")
    if (!stacked.matches && detail?.getBoundingClientRect().top < 0) {
      detail.scrollIntoView({ behavior: reducedMotion.matches ? "instant" : "smooth" })
    }
  }

  place() {
    const detail = document.getElementById("package")
    const item = this.element.querySelector("[aria-current]")?.closest("li")
    if (!detail) return

    if (stacked.matches && item) item.append(detail)
    else this.element.closest(".split")?.append(detail)
  }
}
