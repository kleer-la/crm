import { Controller } from "@hotwired/stimulus"

// Search box for linking a conversation to a customer or prospect. Typing loads the
// matches into the linkable_results frame; each match is a button that submits the link.
export default class extends Controller {
  static targets = ["input", "results"]
  static values = { url: String }

  search() {
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => {
      const query = this.inputTarget.value.trim()
      if (query.length < 2) return this.close()

      const url = new URL(this.urlValue, window.location.origin)
      url.searchParams.set("q", query)
      this.frame.src = url.toString()
      this.resultsTarget.classList.remove("hidden")
    }, 250)
  }

  close() {
    this.resultsTarget.classList.add("hidden")
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) this.close()
  }

  disconnect() {
    clearTimeout(this.timeout)
  }

  get frame() {
    return this.resultsTarget.querySelector("turbo-frame")
  }
}
