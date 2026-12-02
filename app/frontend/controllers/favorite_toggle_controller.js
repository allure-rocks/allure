import { Controller } from "@hotwired/stimulus";

// The star of a course (DESIGN.md §20.6). A plain form submission reloads the
// page and puts the reader back at the top of the list, while the only thing
// that changes is the star. The server answers an out-of-band post with the
// star's own markup, freshly rendered, and the wrapper takes its place: the
// list keeps its scroll and the form always carries a valid token. Without
// JavaScript the form posts normally, redirects back, and the page re-renders.
export default class extends Controller {
  connect() {
    this.abortController = new AbortController();
  }

  disconnect() {
    this.abortController.abort();
  }

  async submit(event) {
    event.preventDefault();
    const form = event.target;
    if (this.pending) return;

    this.pending = true;
    try {
      const response = await fetch(form.action, {
        method: "POST",
        body: new FormData(form),
        headers: { Accept: "text/html", "X-Requested-With": "XMLHttpRequest" },
        credentials: "same-origin",
        signal: this.abortController.signal,
      });
      if (!response.ok) throw new Error(`favorite failed: ${response.status}`);

      this.element.outerHTML = await response.text();
    } catch (error) {
      if (error.name !== "AbortError") form.submit();
    } finally {
      this.pending = false;
    }
  }
}
