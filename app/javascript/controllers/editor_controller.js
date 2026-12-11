import { Controller } from "@hotwired/stimulus"

// Continuous-editor T1 (S7) + T2a: mounts Tiptap on the note page for the
// note's ONE continuous rich-text document, stored as JSON on `notes.body`
// (PATCH /notes/:id — same endpoint/authorization as the title autosave).
//
// T2a: Tiptap is imported DYNAMICALLY inside connect(). Controllers are
// eager-loaded on every page (controllers/index.js), so the T1 static
// imports pulled the ~560 KB of tiptap/prosemirror modules into every
// page load; the dynamic import fetches them only where an editor
// actually mounts (a board page requests none — pinned by a system spec).
// disconnect() stays safe if it fires before the import resolves.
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
//
// Autosave robustness (T2a): a pending save is FLUSHED when the editor
// disconnects (Turbo navigation to another note) or the page hides/unloads
// (pagehide, visibilitychange to hidden) instead of being dropped, using
// fetch(..., { keepalive: true }) under KEEPALIVE_MAX_BYTES so the request
// survives the unload; the debounce timer is cleared only AFTER the flush's
// fetch was started. A failed save shows the Spanish error status and keeps
// the document dirty, so the next edit (or the browser `online` event)
// retries — the content is never silently dropped. Statuses are rendered
// in the `status` target next to the document (aria-live="polite").
const SAVE_DEBOUNCE_MS = 500

// Browsers refuse keepalive request bodies beyond ~64 KB; flushes under
// this serialized size use keepalive, larger ones fall back to a normal
// fetch (the debounced path on a live page never needs keepalive).
const KEEPALIVE_MAX_BYTES = 60 * 1024

// Save-status texts (Spanish UI; kept as constants, rendered by `status`).
const STATUS_SAVING = 'Guardando…'
const STATUS_SAVED = 'Guardado'
const STATUS_FAILED = 'No se pudo guardar. Reintentando al seguir escribiendo.'

const EMPTY_DOCUMENT = { type: "doc", content: [] }

export default class extends Controller {
  static values = { url: String, body: String }
  static targets = ["surface", "status"]

  connect() {
    this.tornDown = false
    this.timeout = null
    this.dirty = false
    this.bindLifecycle()
    Promise.all([import("@tiptap/core"), import("@tiptap/starter-kit")])
      .then(([{ Editor }, { default: StarterKit }]) => {
        if (this.tornDown) return
        this.editor = new Editor({
          element: this.surfaceTarget,
          extensions: [StarterKit.configure(this.starterKitOptions())],
          content: this.initialDocument()
        })
        this.editor.on("update", () => this.scheduleSave())
      })
  }

  disconnect() {
    this.tornDown = true
    this.flushPendingSave()
    this.unbindLifecycle()
    clearTimeout(this.timeout)
    this.timeout = null
    this.editor?.destroy()
    this.editor = null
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
    this.timeout = setTimeout(() => {
      this.timeout = null
      this.save()
    }, SAVE_DEBOUNCE_MS)
  }

  // Debounced save on a live page: normal fetch.
  async save() {
    if (!this.editor) return
    await this.performSave(this.serializedPayload(), false)
  }

  // Fire a pending save right now (disconnect / pagehide / tab hidden).
  // The fetch is STARTED first; only then is the debounce timer cleared —
  // an early teardown must never cancel the flush it just triggered. Also
  // retries after a previously failed save (dirty), so leaving the note
  // never drops the last edit.
  flushPendingSave() {
    if (!this.timeout && !this.dirty) return
    const payload = this.serializedPayload()
    const keepalive = new TextEncoder().encode(payload).byteLength < KEEPALIVE_MAX_BYTES
    this.performSave(payload, keepalive)
    clearTimeout(this.timeout)
    this.timeout = null
  }

  async performSave(payload, keepalive) {
    this.setStatus(STATUS_SAVING)
    try {
      const response = await fetch(this.urlValue, {
        method: "PATCH",
        headers: { "Content-Type": "application/json", "X-CSRF-Token": this.csrfToken() },
        body: payload,
        ...(keepalive ? { keepalive: true } : {})
      })
      if (response.ok) {
        this.dirty = false
        this.setStatus(STATUS_SAVED)
      } else {
        this.markSaveFailed()
      }
    } catch {
      this.markSaveFailed()
    }
  }

  // A failed save keeps the document dirty: the next edit (update event)
  // schedules a retry, the browser `online` event retries immediately,
  // and disconnect flushes it — content is never silently dropped.
  markSaveFailed() {
    this.dirty = true
    this.setStatus(STATUS_FAILED)
  }

  setStatus(text) {
    if (!this.hasStatusTarget) return
    this.statusTarget.textContent = text
    this.statusTarget.hidden = false
    this.statusTarget.classList.toggle("note-editor__save-status--error", text === STATUS_FAILED)
  }

  serializedPayload() {
    return JSON.stringify({ note: { body: this.editor.getJSON() } })
  }

  bindLifecycle() {
    this.onPageHide = () => this.flushPendingSave()
    this.onVisibilityChange = () => {
      if (document.visibilityState === "hidden") this.flushPendingSave()
    }
    this.onOnline = () => {
      if (this.dirty) this.save()
    }
    window.addEventListener("pagehide", this.onPageHide)
    document.addEventListener("visibilitychange", this.onVisibilityChange)
    window.addEventListener("online", this.onOnline)
  }

  unbindLifecycle() {
    window.removeEventListener("pagehide", this.onPageHide)
    document.removeEventListener("visibilitychange", this.onVisibilityChange)
    window.removeEventListener("online", this.onOnline)
  }

  csrfToken() {
    return document.querySelector('meta[name="csrf-token"]')?.content
  }
}
