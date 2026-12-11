import { Editor } from "@tiptap/core"
import StarterKit from "@tiptap/starter-kit"
import { Controller } from "@hotwired/stimulus"

// Continuous-editor T1 (S7): mounts Tiptap on the note page for the note's
// ONE continuous rich-text document, stored as JSON on `notes.body`
// (PATCH /notes/:id — same endpoint/authorization as the title autosave).
//
// Deliberately minimal for this slice: StarterKit is limited to what the
// server-side allowlist (app/models/notes/document.rb: doc, paragraph,
// text, heading 1-3, hardBreak + bold/italic/strike marks) supports —
// everything else (lists, code, blockquote, horizontal rule, link,
// underline, drop/gap cursors, trailing node) is
// disabled until its slice arrives. No toolbar, no slash menu — T2-T5.
//
// The initial document is embedded by notes/_editor.html.erb as JSON in a
// data attribute (never raw HTML) and handed to Tiptap as `content`; on
// every document change a debounced save PATCHes the JSON document back.
const SAVE_DEBOUNCE_MS = 500

const EMPTY_DOCUMENT = { type: "doc", content: [] }

export default class extends Controller {
  static values = { url: String, body: String }

  connect() {
    this.editor = new Editor({
      element: this.element,
      extensions: [StarterKit.configure(this.starterKitOptions())],
      content: this.initialDocument()
    })
    this.editor.on("update", () => this.scheduleSave())
  }

  disconnect() {
    clearTimeout(this.timeout)
    this.editor?.destroy()
  }

  // Everything not in the server allowlist is off; `false` values fully
  // remove those extensions (no node/mark of that type in the schema), so
  // the browser and the server allowlist can never drift apart.
  starterKitOptions() {
    return {
      blockquote: false,
      bulletList: false,
      code: false,
      codeBlock: false,
      dropcursor: false,
      gapcursor: false,
      horizontalRule: false,
      heading: { levels: [1, 2, 3] },
      listItem: false,
      listKeymap: false,
      link: false,
      orderedList: false,
      trailingNode: false,
      underline: false
    }
  }

  initialDocument() {
    try {
      const parsed = JSON.parse(this.bodyValue)
      return parsed?.type === "doc" ? parsed : EMPTY_DOCUMENT
    } catch {
      return EMPTY_DOCUMENT
    }
  }

  scheduleSave() {
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.save(), SAVE_DEBOUNCE_MS)
  }

  async save() {
    await fetch(this.urlValue, {
      method: "PATCH",
      headers: { "Content-Type": "application/json", "X-CSRF-Token": this.csrfToken() },
      body: JSON.stringify({ note: { body: this.editor.getJSON() } })
    })
  }

  csrfToken() {
    return document.querySelector('meta[name="csrf-token"]')?.content
  }
}
