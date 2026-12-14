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
// Deliberately limited: StarterKit is limited to what the server-side
// allowlist (app/models/notes/document.rb) supports — doc, paragraph,
// text, heading 1-3, hardBreak, the flat lists, the checklist and the
// code block + bold/italic/strike marks; everything else (blockquote,
// horizontal rule, link, underline, ordered list, drop/gap cursors,
// trailing node) is disabled until its slice arrives. The `/` slash menu
// (T4) is its own module: editor/slash_commands.js.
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
//
// T2b (S3): a FLOATING formatting bar (Tiptap BubbleMenu, like
// Confluence/Notion) appears over a non-empty text selection — the bar's
// buttons apply exactly the commands the server allowlist accepts
// (app/models/notes/document.rb: bold, italic, strike, paragraph, heading
// 1-3) and nothing else, and Tiptap's default keyboard shortcuts (Mod-b,
// Mod-i, Mod-Shift-s, Mod-Alt-0/1/2/3) work alongside it because the marks
// and heading extensions behind them were already enabled by StarterKit.
// The bubble-menu import is dynamic like the rest of Tiptap (preload:
// false on its pins — a board page must keep requesting no editor
// modules). The bar element is rendered server-side by
// notes/_editor.html.erb; the BubbleMenu view positions it over the
// selection and shows/hides it (visibility/opacity); the controller only
// keeps its buttons' aria-pressed state in sync with the document.
//
// T3 (S4, S6): the FLAT lists (bullet + checklist) and the code block.
// The Tiptap item nodes are extended so their content is EXACTLY ONE
// paragraph — no nesting, no ordered lists, mirroring the server
// validator — and StarterKit's own bulletList/listKeymap/codeBlock are
// enabled again (orderedList stays off). The typed shortcuts are Tiptap's
// own input rules, all default: `- ` or `* ` starts a bullet list,
// `[ ] `/`[x] ` starts a checklist item, three backticks (+ optional
// language word, stored in codeBlock attrs.language) start a code block;
// Enter/Backspace split/lift list items (ListItem + ListKeymap), the
// checkbox toggles taskItem attrs.checked, and the extra Mod-Shift-8 /
// Mod-Shift-9 / Mod-Alt-c bindings are Tiptap's own defaults, not
// invented here.
//
// T4 (S6): the `/` slash menu (Confluence-like). The command list and the
// suggestion wiring live in editor/slash_commands.js (its own module so
// this controller stays readable); it is imported DYNAMICALLY here with
// the rest of the editor and pushed as one more extension — its pins
// carry preload: false, so a board page keeps requesting no editor
// modules (pinned by a system spec).
const SAVE_DEBOUNCE_MS = 500

// Browsers refuse keepalive request bodies beyond ~64 KB; flushes under
// this serialized size use keepalive, larger ones fall back to a normal
// fetch (the debounced path on a live page never needs keepalive).
const KEEPALIVE_MAX_BYTES = 60 * 1024

// Save-status texts (Spanish UI; kept as constants, rendered by `status`).
const STATUS_SAVING = 'Guardando…'
const STATUS_SAVED = 'Guardado'
const STATUS_FAILED = 'No se pudo guardar. Reintentando al seguir escribiendo.'

// Placeholder shown in the empty document (Spanish UI, T2b/S1 + T4/S6:
// mentions the / menu); rendered by Tiptap's Placeholder extension via the
// `is-editor-empty` CSS class.
const PLACEHOLDER_TEXT = 'Escribe aquí, usa / para insertar o selecciona texto para darle formato'

// An empty document is normalized to ONE empty paragraph (Tiptap's own
// empty-doc shape): T2b's Placeholder decoration attaches to a node, so an
// empty document must contain a paragraph for the prompt to render
// against. The server validator accepts a paragraph with no content
// (app/models/notes/document.rb: paragraph children default to []).
const EMPTY_DOCUMENT = { type: "doc", content: [{ type: "paragraph" }] }

export default class extends Controller {
  static values = { url: String, body: String }
  static targets = ["surface", "status", "bubbleMenu"]

  connect() {
    this.tornDown = false
    this.timeout = null
    this.dirty = false
    this.bindLifecycle()
    Promise.all([
      import("@tiptap/core"),
      import("@tiptap/starter-kit"),
      import("@tiptap/extension-bubble-menu"),
      import("@tiptap/extensions"),
      // T3 (S4): TaskList/TaskItem are NOT in StarterKit (it only ships
      // BulletList/ListItem/OrderedList/ListKeymap from this package), and
      // the item nodes must be extended for the FLAT content rule.
      import("@tiptap/extension-list"),
      // T4 (S6): the `/` slash menu — see editor/slash_commands.js.
      import("editor/slash_commands")
    ])
      .then(([
        { Editor },
        { default: StarterKit },
        { BubbleMenu },
        { Placeholder },
        { ListItem, TaskList, TaskItem },
        { default: SlashCommands }
      ]) => {
        if (this.tornDown) return
        // T3 (S4): flat items — exactly ONE paragraph per item, so the
        // browser can never produce the nested shapes the server rejects.
        const FlatListItem = ListItem.extend({ content: "paragraph" })
        const FlatTaskItem = TaskItem.extend({ content: "paragraph" })
        const extensions = [
          StarterKit.configure(this.starterKitOptions()),
          // T2b (S1): the Spanish placeholder in the empty document.
          // StarterKit does NOT include Placeholder — it lives in the
          // separate @tiptap/extensions package.
          Placeholder.configure({ placeholder: PLACEHOLDER_TEXT }),
          FlatListItem,
          TaskList,
          FlatTaskItem,
          // T4b: the `/` slash menu must be the LAST extension — Tiptap
          // builds the plugin list in REVERSED extension order (equal
          // priorities keep it), and ListItem/TaskItem bind Enter to
          // splitListItem: with the menu earlier in the array their keymap
          // ran first and swallowed the Enter that runs a command from
          // inside a list/task item (the menu closed and the item just
          // split instead). Last here = its suggestion plugin is FIRST for
          // keydowns; while no query is active it lets every key fall
          // through, so nothing else changes.
          SlashCommands
        ]
        if (this.hasBubbleMenuTarget) {
          extensions.push(BubbleMenu.configure({ element: this.bubbleMenuTarget }))
        }
        this.editor = new Editor({
          element: this.surfaceTarget,
          extensions,
          content: this.initialDocument()
        })
        this.editor.on("update", () => this.scheduleSave())
        // T2b: the bar's buttons must reflect the active mark/heading of the
        // selection (aria-pressed); every transaction that could change it
        // (doc or selection) re-syncs them.
        this.editor.on("transaction", () => this.syncBubbleMenuState())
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

  // Mousedown is cancelled so pressing a bar button never moves the
  // caret/clears the text selection (the browser's default would start a
  // new selection gesture outside the contenteditable) — the command then
  // applies to the selection the bar is anchored over.
  keepSelection(event) { event.preventDefault() }

  // T2b (S3): floating-bar actions. `chain().focus()` returns focus to the
  // document so the selection (and the bar over it) survives the click, and
  // each command maps to one allowlisted node/mark — there is deliberately
  // no command here for anything the server validator would reject.
  bold() { this.runCommand((chain) => chain.toggleBold()) }

  italic() { this.runCommand((chain) => chain.toggleItalic()) }

  strike() { this.runCommand((chain) => chain.toggleStrike()) }

  heading1() { this.runCommand((chain) => chain.toggleHeading({ level: 1 })) }

  heading2() { this.runCommand((chain) => chain.toggleHeading({ level: 2 })) }

  heading3() { this.runCommand((chain) => chain.toggleHeading({ level: 3 })) }

  normalText() { this.runCommand((chain) => chain.setParagraph()) }

  runCommand(build) {
    if (!this.editor) return
    build(this.editor.chain().focus()).run()
    this.syncBubbleMenuState()
  }

  // Keeps every bar button's aria-pressed in sync with the mark/heading
  // state at the current selection, disables any button whose command
  // cannot apply here (T3: no headings inside list items, task items or
  // code blocks; no marks inside a code block), and hides the whole bar
  // inside a code block — no button ever silently does nothing.
  syncBubbleMenuState() {
    if (!this.editor || !this.hasBubbleMenuTarget) return
    this.bubbleMenuTarget.hidden = this.editor.isActive("codeBlock")
    this.bubbleMenuTarget.querySelectorAll("button[data-format]").forEach((button) => {
      button.setAttribute("aria-pressed", String(this.formatActive(button.dataset.format)))
      button.toggleAttribute("disabled", !this.formatApplies(button.dataset.format))
    })
  }

  formatActive(format) {
    switch (format) {
      case "bold": return this.editor.isActive("bold")
      case "italic": return this.editor.isActive("italic")
      case "strike": return this.editor.isActive("strike")
      case "heading1": return this.editor.isActive("heading", { level: 1 })
      case "heading2": return this.editor.isActive("heading", { level: 2 })
      case "heading3": return this.editor.isActive("heading", { level: 3 })
      default: return this.editor.isActive("paragraph")
    }
  }

  // T3: schema-driven applicability via editor.can() — inside a list item
  // the flat content rule makes a heading replacement impossible, inside a
  // code block the schema allows no marks and no headings.
  formatApplies(format) {
    switch (format) {
      case "bold": return this.editor.can().toggleBold()
      case "italic": return this.editor.can().toggleItalic()
      case "strike": return this.editor.can().toggleStrike()
      case "heading1": return this.editor.can().toggleHeading({ level: 1 })
      case "heading2": return this.editor.can().toggleHeading({ level: 2 })
      case "heading3": return this.editor.can().toggleHeading({ level: 3 })
      default: return this.editor.can().setParagraph()
    }
  }

  // Everything not in the server allowlist is off; `false` values fully
  // remove those extensions (no node/mark of that type in the schema), so
  // the browser and the server allowlist can never drift apart. T3 (S4,
  // S6): bulletList, listKeymap and codeBlock are enabled again (the flat
  // ListItem is added separately above; codeBlock keeps Tiptap's own
  // backtick input rule and Mod-Alt-c); orderedList and the inline code
  // mark stay off.
  starterKitOptions() {
    return {
      blockquote: false,
      code: false,
      dropcursor: false,
      gapcursor: false,
      horizontalRule: false,
      heading: { levels: [1, 2, 3] },
      listItem: false,
      link: false,
      orderedList: false,
      trailingNode: false,
      underline: false
    }
  }

  initialDocument() {
    try {
      const parsed = JSON.parse(this.bodyValue)
      // A stored doc with no content (the DB default) is normalized to the
      // one-empty-paragraph shape — see EMPTY_DOCUMENT above.
      return parsed?.type === "doc" && parsed.content?.length ? parsed : EMPTY_DOCUMENT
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
