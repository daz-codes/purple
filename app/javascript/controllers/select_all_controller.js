import { Controller } from "@hotwired/stimulus"

// Selects all of a message's text, as Ctrl+A does, which shows up text that's the same colour as its
// background. Like hovering over a link, it's free and needs no move: the text is already on the page.
export default class extends Controller {
  static targets = [ "body" ]

  select() {
    window.getSelection().selectAllChildren(this.bodyTarget)
  }
}
