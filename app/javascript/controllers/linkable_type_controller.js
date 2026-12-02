import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { url: String, contextUrl: String }

  change(event) {
    const type = event.target.value
    const frame = document.getElementById("linkable_id_select")
    if (!frame) return

    if (type) {
      frame.src = `${this.urlValue}?linkable_type=${encodeURIComponent(type)}`
    } else {
      frame.src = this.urlValue
    }

    // The company select is being replaced, so the old company's context no longer applies.
    this.clearContext()
  }

  // Optional: only forms that render a client_context frame set contextUrlValue.
  loadContext(event) {
    const frame = document.getElementById("client_context")
    if (!frame || !this.hasContextUrlValue) return

    const id = event.target.value
    const type = this.element.querySelector("select[name$='[linkable_type]']")?.value
    if (!id || !type) return this.clearContext()

    const url = new URL(this.contextUrlValue, window.location.origin)
    url.searchParams.set("linkable_type", type)
    url.searchParams.set("linkable_id", id)
    frame.src = url.toString()
  }

  clearContext() {
    const frame = document.getElementById("client_context")
    if (!frame || !this.hasContextUrlValue) return
    frame.removeAttribute("src")
    frame.innerHTML = ""
  }
}
