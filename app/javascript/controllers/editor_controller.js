import { Controller } from "@hotwired/stimulus"
import {
  acknowledge, currentSession, discard, draftKey, newWriter, overwrite, record, refuse, restore, serialize, superseded
} from "editor/note_drafts"
import { freshNotePage } from "editor/session"
import { forgetUnsaved, notifyNoteConflict } from "failed_responses"

// D1: Backspace in the trailing empty paragraph after a table would delete
// it (breaking the invariant on the next save), and the delete+re-append
// round-trip also leaves the caret inside the table, so the next key typed
// went into a cell. The paragraph is the document's typing anchor below
// the table, not user content — Backspace is swallowed there (removing a
// table is T5b's row/column controls). The check stays cheap and false
// everywhere else.
function caretInTrailingEmptyParagraphAfterTable(state) {
  const { $from, empty } = state.selection
  const doc = state.doc
  const lastChild = doc.lastChild
  return empty && $from.parent === lastChild && lastChild?.type.name === "paragraph" &&
    lastChild.content.size === 0 && doc.maybeChild(doc.childCount - 2)?.type.name === "table"
}

// T5a (D3): the SAME caps as the server's CellAttrs module
// (app/models/notes/document/cell_attrs.rb) — a pasted cell must clamp to
// what the server accepts, or the note would stop saving entirely.
const MAX_CELL_SPAN = 50
const MAX_COLUMN_WIDTH = 4000

// D3: pasted colspan/rowspan clamp to 1..MAX_CELL_SPAN (non-numeric or <1
// become 1); pasted colwidth becomes an array of integers each clamped to
// 1..MAX_COLUMN_WIDTH with non-numeric entries DROPPED (an empty result is
// null) — a pasted <col width="auto"> parses to [null] without this, and
// Rails then stores [] instead of the editor's JSON.
const clampSpanAttr = (raw) => {
  const span = Number.parseInt(raw, 10)
  if (Number.isNaN(span) || span < 1) return 1
  return Math.min(span, MAX_CELL_SPAN)
}

const clampColwidthAttr = (raw) => {
  if (!raw) return null
  const widths = String(raw)
    .split(",")
    .map((value) => Number.parseInt(value.trim(), 10))
    .filter((width) => !Number.isNaN(width) && width >= 1)
    .map((width) => Math.min(width, MAX_COLUMN_WIDTH))
  return widths.length ? widths : null
}

// T5b (S4): the table controls bar anchored above the caret's table; the
// gap matches the / menu's offset (both floating-ui popups).
const TABLE_BAR_GAP_PX = 4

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
// text, heading 1-3, hardBreak, the flat lists (bullet + ordered, V5/S5),
// the checklist and the code block + bold/italic/strike marks; everything
// else (blockquote, horizontal rule, link, underline, drop cursor,
// trailing node) is disabled until its slice arrives (the gap cursor is
// BACK for tables, see D5). The `/` slash menu
// (T4) is its own module: editor/slash_commands.js.
//
// The initial document is embedded by notes/_editor.html.erb as JSON in a
// data attribute (never raw HTML) and handed to Tiptap as `content`; on
// every document change a debounced save PATCHes the JSON document back.
// The page is never cached by Turbo (notes/show), so Back and Forward mount
// from what the server holds.
//
// Version conflicts (Notes::BodyWrite): each save names the body version its
// text started from and this editor. A save somebody else's write made stale is
// answered 409; the editor then stops saving, turns read-only and keeps the
// text (also through a reload) until the user takes the newer version or
// overwrites it with this one.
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
// What a torn-down editor cannot retry is kept in the browser
// (editor/note_drafts.js): every document is recorded there as it is sent,
// and the next mount of the note shows it, and saves it if needed, unless
// the server has a newer version written elsewhere. A save refused for a
// stale CSRF token is sent once more with a fresh one; an expired session
// asks to sign in again.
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
// paragraph — no nesting, mirroring the server validator — and
// StarterKit's own bulletList/listKeymap/codeBlock are enabled again (the
// ordered list is StarterKit's own OrderedList, V5/S5, with the flat item
// and clamped attrs — see ClampedOrderedList). The typed shortcuts are
// Tiptap's own input rules, all default: `- ` or `* ` starts a bullet list,
// `1. ` starts a numbered list (V5/S5), `[ ] `/`[x] ` starts a checklist
// item, three backticks (+ optional language word, stored in codeBlock
// attrs.language) start a code block; Enter/Backspace split/lift list items
// (ListItem + ListKeymap), the checkbox toggles taskItem attrs.checked,
// and the extra Mod-Shift-7/8/9 / Mod-Alt-c bindings are Tiptap's own
// defaults, not invented here.
//
// T4 (S6): the `/` slash menu (Confluence-like). The command list and the
// suggestion wiring live in editor/slash_commands.js (its own module so
// this controller stays readable); it is imported DYNAMICALLY here with
// the rest of the editor and pushed as one more extension — its pins
// carry preload: false, so a board page keeps requesting no editor
// modules (pinned by a system spec).
// visual-improvements V2 (S2): autosave timing. A save fires DEBOUNCE ms
// after the LAST edit (trailing debounce), but never later than MAX_WAIT ms
// after the FIRST unsaved edit, so a user who types without a pause still
// gets saved. Both are Stimulus values (data-editor-debounce-ms-value /
// data-editor-max-wait-ms-value) so the system specs can shorten them; the
// defaults are the production strategy. Only ONE save is in flight at a
// time: an edit that comes due meanwhile queues exactly one follow-up that
// sends the document as it is WHEN it starts (see save()).
const DEFAULT_SAVE_DEBOUNCE_MS = 1500
const DEFAULT_SAVE_MAX_WAIT_MS = 10000

// Browsers refuse keepalive request bodies beyond ~64 KB; flushes under
// this serialized size use keepalive, larger ones fall back to a normal
// fetch (the debounced path on a live page never needs keepalive).
const KEEPALIVE_MAX_BYTES = 60 * 1024

// Save-status texts (Spanish UI; kept as constants, rendered by `status`).
const STATUS_SAVING = 'Guardando…'
const STATUS_SAVED = 'Guardado'
const STATUS_FAILED = 'No se pudo guardar. Reintentando al seguir escribiendo.'
const STATUS_RECOVERING = 'Recuperando cambios sin guardar…'
const STATUS_RECOVERED = 'Cambios sin guardar recuperados y guardados.'
// Followed by the sign-in link and STATUS_SIGNED_OUT_END.
const STATUS_SIGNED_OUT = 'Tu sesión terminó. El texto se conserva en esta pestaña: '
const SIGN_IN_LINK = 'inicia sesión de nuevo'
const STATUS_SIGNED_OUT_END = ' para guardarlo.'
const STATUS_LOAD_FAILED = 'No se pudo cargar la versión nueva. Inténtalo de nuevo.'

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
  static values = {
    url: String,
    body: String,
    version: Number,
    bodyVersion: Number,
    userId: Number,
    signInUrl: String,
    debounceMs: { type: Number, default: DEFAULT_SAVE_DEBOUNCE_MS },
    maxWaitMs: { type: Number, default: DEFAULT_SAVE_MAX_WAIT_MS }
  }
  static targets = ["surface", "status", "conflict", "bubbleMenu", "tableControls", "toolbar", "toolbarStyle"]

  connect() {
    this.tornDown = false
    this.timeout = null
    this.maxTimeout = null
    this.saving = false
    this.queued = false
    this.dirty = false
    this.conflicted = false
    this.draftKey = draftKey(this.userIdValue, this.urlValue)
    this.draftSession = currentSession()
    this.resetStatus()
    if (this.hasConflictTarget) this.conflictTarget.hidden = true
    this.tableControlsDismissedCell = null
    this.tableControlsAnchor = null
    this.positioningStop = null
    this.tableControlsHideTimer = null
    // T5b: the extensions defined below run their handlers with the
    // EXTENSION as context — the Stimulus controller is captured here so
    // their shortcuts can reach its methods.
    const controller = this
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
      // T5a (S4): the official table extension (vendored, exact version —
      // see config/importmap.rb).
      import("@tiptap/extension-table"),
      // T5b (S4): TextSelection re-places the caret INSIDE the same
      // transaction as the table command (one undo step) and floating-ui
      // anchors the controls bar above the caret's table.
      import("@tiptap/pm/state"),
      import("@floating-ui/dom"),
      // T4 (S6): the `/` slash menu — see editor/slash_commands.js.
      import("editor/slash_commands"),
      // T6 (S4): the colored callout block — see editor/callout.js.
      import("editor/callout")
    ])
      .then(([
        { Editor, Extension },
        { default: StarterKit },
        { BubbleMenu },
        { Placeholder, TrailingNode },
        { ListItem, OrderedList, TaskList, TaskItem },
        { Table, TableRow, TableCell, TableHeader },
        { TextSelection },
        { autoUpdate, computePosition, flip, offset, shift },
        { default: SlashCommands },
        { default: Callout }
      ]) => {
        if (this.tornDown) return
        // T5b: captured for the event-handler methods below (the actions
        // run long after this mount promise resolved).
        this.pmTextSelection = TextSelection
        this.floatingUi = { autoUpdate, computePosition, flip, offset, shift }
        // T3 (S4): flat items — exactly ONE paragraph per item, so the
        // browser can never produce the nested shapes the server rejects.
        // V5 (S5): BOTH list types (bullet + ordered) share this item node.
        const FlatListItem = ListItem.extend({ content: "paragraph" })
        const FlatTaskItem = TaskItem.extend({ content: "paragraph" })
        // V5 (S5): StarterKit's own OrderedList (no new pin needed), with
        // the PASTED list's attrs clamped to what the server validator
        // accepts (the same guard the table cells have, D3): `start` parses
        // to an Integer clamped into 1..9999 and `type` is always null, so
        // a pasted <ol type="a" start="0"> can never serialize a document
        // Notes::Document would reject (the note would stop saving).
        const MAX_ORDERED_LIST_START = 9999
        const ClampedOrderedList = OrderedList.extend({
          addAttributes() {
            const attrs = this.parent?.()
            return {
              ...attrs,
              start: {
                ...attrs.start,
                parseHTML: (element) => {
                  const raw = Number.parseInt(element.getAttribute("start"), 10)
                  if (Number.isNaN(raw) || raw < 1) return 1
                  return Math.min(raw, MAX_ORDERED_LIST_START)
                }
              },
              type: { ...attrs.type, parseHTML: () => null }
            }
          }
        })
        // T5a (S4): table cells hold ONE OR MORE paragraphs ONLY (no lists,
        // headings or code blocks inside a cell — the server validator
        // mirrors this), and the cell `align` attribute is DROPPED so a
        // cell serializes attrs EXACTLY {colspan, rowspan, colwidth},
        // which is the shape app/models/notes/document.rb accepts.
        const dropAlign = (attrs) => {
          const { align, ...rest } = attrs || {}
          return rest
        }
        // D3: the clamps ride on the cells' parseHTML (the DOM paste path),
        // shared by cell and header.
        const withClampedCellAttrs = (attrs) => {
          return {
            ...attrs,
            colspan: { ...attrs.colspan, parseHTML: (element) => clampSpanAttr(element.getAttribute("colspan")) },
            rowspan: { ...attrs.rowspan, parseHTML: (element) => clampSpanAttr(element.getAttribute("rowspan")) },
            colwidth: {
              ...attrs.colwidth,
              parseHTML: (element) => clampColwidthAttr(element.getAttribute("colwidth"))
            }
          }
        }
        const FlatTableCell = TableCell.extend({
          content: "paragraph+",
          addAttributes() { return withClampedCellAttrs(dropAlign(this.parent?.())) }
        })
        const FlatTableHeader = TableHeader.extend({
          content: "paragraph+",
          addAttributes() { return withClampedCellAttrs(dropAlign(this.parent?.())) }
        })
        // D2: Tab/Shift-Tab keep Tiptap's own cell navigation (Tab in the
        // last cell still adds a row; Shift-Tab in the first cell still
        // leaves the editor to the normal tab order) but the caret must
        // rest COLLAPSED at the END of the destination cell's text:
        // prosemirror-tables' goToNextCell/goToPreviousCell select the
        // whole destination cell content, so the next key typed REPLACED
        // the user's text. The parent's shortcuts are kept (Backspace and
        // Delete still delete a table whose cells are all selected).
        // D1: the Backspace guard for the trailing paragraph (see
        // caretInTrailingEmptyParagraphAfterTable above) — placed after
        // StarterKit in the array so its keymap wins over the base
        // Backspace delete.
        const KeepTrailingParagraph = Extension.create({
          name: "keepTrailingParagraph",
          addKeyboardShortcuts() {
            return {
              Backspace: ({ editor }) => caretInTrailingEmptyParagraphAfterTable(editor.state)
            }
          }
        })
        const FlatTable = Table.extend({
          addKeyboardShortcuts() {
            const collapseAtDestinationEnd = () => {
              const { selection } = this.editor.state
              this.editor.commands.setTextSelection(selection.to)
            }
            return {
              ...this.parent?.(),
              Tab: () => {
                if (this.editor.commands.goToNextCell()) {
                  collapseAtDestinationEnd()
                  return true
                }
                if (!this.editor.can().addRowAfter()) return false
                this.editor.chain().addRowAfter().goToNextCell().run()
                collapseAtDestinationEnd()
                return true
              },
              "Shift-Tab": () => {
                if (!this.editor.commands.goToPreviousCell()) return false
                collapseAtDestinationEnd()
                return true
              },
              // T5b: the table controls must be reachable WITHOUT a mouse
              // (the floating formatting bar never could). No Tiptap
              // default binds Mod-Alt-t — headings use Mod-Alt-1/2/3, code
              // Mod-Alt-c, lists Mod-Shift-8/9 — and prosemirror-keymap
              // resolves Alt chords even where the browser reports the
              // composed character (macOS). The visible hint in the bar
              // names the PLATFORM key (⌘⌥T on macOS). NOTE: inside
              // addKeyboardShortcuts `this` is the EXTENSION (that is why
              // collapseAtDestinationEnd reads this.editor) — the
              // controller is captured as `controller`.
              "Mod-Alt-t": () => {
                if (!controller.caretCellCoords()) return false
                controller.openTableControls()
                return true
              }
            }
          }
        })
        const extensions = [
          StarterKit.configure(this.starterKitOptions()),
          // T2b (S1): the Spanish placeholder in the empty document.
          // StarterKit does NOT include Placeholder — it lives in the
          // separate @tiptap/extensions package.
          Placeholder.configure({ placeholder: PLACEHOLDER_TEXT }),
          FlatListItem,
          // V5 (S5): the numbered list — StarterKit bundles OrderedList (its
          // default keyboard shortcut Mod-Shift-7 and its typed `1. ` input
          // rule ship with it); the items are the FlatListItem above.
          ClampedOrderedList,
          TaskList,
          FlatTaskItem,
          // T5a (S4): tables — no column resizing (resizable: false) and a
          // 96px minimum cell width (rendered into the col elements by the
          // table's node view; a wide table then overflows the wrapper and
          // scrolls instead of squeezing). Tab/Shift-Tab between cells and
          // Tab in the last cell adding a row are Tiptap's own defaults.
          FlatTable.configure({ resizable: false, cellMinWidth: 96 }),
          TableRow,
          FlatTableCell,
          FlatTableHeader,
          // D1: the empty paragraph after a table is an INVARIANT — a table
          // must never be the document's last node (with the drop/gap
          // cursors' limited roles there is no place left for the caret).
          // Tiptap's TrailingNode, LIMITED to tables via notAfter: the
          // trailing paragraph is added inside the SAME dispatch (one undo
          // step) ONLY when a change leaves a table as the last node —
          // paragraphs, headings, lists and code blocks keep their stored
          // shapes (pinned by the T3/T4 specs; paragraph is excluded as the
          // trailing node itself, the rest explicitly).
          TrailingNode.configure({
            node: "paragraph",
            notAfter: ["paragraph", "heading", "bulletList", "orderedList", "taskList", "codeBlock", "callout"]
          }),
          KeepTrailingParagraph,
          // T6 (S4): colored callouts (/info /exito /advertencia /error).
          Callout,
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
        // Read here, not in connect: the editor being left has recorded its
        // last document by now.
        const rendered = serialize(this.initialDocument())
        const restored = restore(this.draftKey, {
          doc: serialize(this.storedDocument()),
          version: this.versionValue,
          base: this.bodyVersionValue
        })
        this.saved = restored.saved
        this.writer = restored.writer || newWriter()
        // The text is on screen now: a notice about it has done its job.
        forgetUnsaved(this.draftKey)
        const unsaved = restored.doc !== restored.saved.doc
        const content = this.documentFrom(JSON.parse(restored.doc))
        this.editor = new Editor({
          element: this.surfaceTarget,
          extensions,
          content
        })
        this.editor.on("update", () => this.scheduleSave())
        // T2b: the bar's buttons must reflect the active mark/heading of the
        // selection (aria-pressed); every transaction that could change it
        // (doc or selection) re-syncs them. T5b: the table controls bar is
        // shown/hidden and its disabled states re-synced on the same event.
        this.editor.on("transaction", ({ transaction }) => {
          this.syncBubbleMenuState()
          this.syncTableControls(transaction)
          // V5 (S5): the fixed toolbar re-syncs on the same events (doc or
          // selection) — see syncToolbarState below.
          this.syncToolbarState()
        })
        // T5b: the bar must not linger when the focus moves somewhere else
        // (a click outside, another field). Every DOM blur dispatches a
        // blur-meta transaction (Tiptap's own handlers), and that
        // transaction runs the deferred hide in syncTableControls — an
        // immediate hide on the blur event itself would kill a focus move
        // that is still in progress (the Mod-Alt-T path focuses a control).
        // T5b: Escape on the bar closes it and returns the focus to the
        // cell (the caret never left it — only the focus did). The focus
        // moves FIRST and DIRECTLY on the view's DOM element: Tiptap's
        // focus() command only moves the DOM focus inside a
        // requestAnimationFrame on desktop, so chaining it here left the
        // button focused while the bar was already hidden — a
        // focused-but-hidden control the next interaction cannot reach
        // (observed: the following keypresses hit an unfocusable active
        // element).
        this.onTableControlsKeydown = (event) => {
          if (event.key !== "Escape") return
          event.preventDefault()
          const coords = this.caretCellCoords()
          if (coords) this.tableControlsDismissedCell = coords.cellPos
          this.editor?.view.dom.focus()
          this.hideTableControls()
        }
        // T5b: the focus LEAVING the bar (Tab past the last control, a
        // click anywhere outside bar and editor) hides it — the editor's
        // own blur never fires once a control has the focus.
        this.onTableControlsFocusout = (event) => {
          const next = event.relatedTarget
          if (this.tableControlsTarget.contains(next)) return
          if (this.editor?.view.dom.contains(next)) return
          this.hideTableControls()
        }
        if (this.hasTableControlsTarget) {
          this.tableControlsTarget.addEventListener("keydown", this.onTableControlsKeydown)
          this.tableControlsTarget.addEventListener("focusout", this.onTableControlsFocusout)
          // The hint names the PLATFORM key (⌘⌥T on macOS, Ctrl+Alt+T
          // elsewhere) — computed from the browser's platform, since the
          // keymap's Mod resolves to Cmd on macOS and Ctrl elsewhere.
          this.syncTableControlsHint()
        }
        // V5 (S5): the toolbar's titles get the platform-aware shortcut
        // hints (⌘B on macOS, Ctrl+B elsewhere), like the table hint.
        this.syncToolbarHints()
        // Refused before (before the trailing paragraph below can save).
        if (restored.conflict) this.showConflict(restored.conflict)
        // D1: a document LOADED with a table as its last node gets its
        // trailing paragraph right on mount — TrailingNode only reacts to
        // dispatched transactions, so one empty transaction runs its
        // appendTransaction here (the appended paragraph lands in the same
        // dispatch and is autosaved; documents not ending in a table are
        // untouched).
        this.editor.view.dispatch(this.editor.state.tr)
        if (unsaved && !restored.conflict) {
          this.dirty = true
          this.save({ recovered: true })
        } else if (!restored.conflict && serialize(content) !== rendered) {
          this.setStatus(STATUS_SAVED)
        }
      })
  }

  disconnect() {
    this.tornDown = true
    this.flushPendingSave()
    this.unbindLifecycle()
    this.clearSaveTimers()
    this.stopTableControlsPositioning()
    clearTimeout(this.tableControlsHideTimer)
    this.tableControlsHideTimer = null
    if (this.hasTableControlsTarget) {
      this.tableControlsTarget.removeEventListener("keydown", this.onTableControlsKeydown)
      this.tableControlsTarget.removeEventListener("focusout", this.onTableControlsFocusout)
    }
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
    this.syncToolbarState()
  }

  // --- V5 (S5): the fixed toolbar ------------------------------------------

  // Mark buttons share the floating bar's commands and active/disabled
  // logic exactly (formatActive/formatApplies above).
  toolbarFormatAction(event) {
    const format = event.currentTarget.dataset.toolbarFormat
    if (format === "bold") this.runCommand((chain) => chain.toggleBold())
    if (format === "italic") this.runCommand((chain) => chain.toggleItalic())
    if (format === "strike") this.runCommand((chain) => chain.toggleStrike())
  }

  // List buttons toggle the three allowlisted lists (bullet, numbered,
  // checklist) — the same Tiptap commands their keyboard shortcuts run.
  toolbarListAction(event) {
    const list = event.currentTarget.dataset.toolbarList
    if (list === "bulletList") this.runCommand((chain) => chain.toggleBulletList())
    if (list === "orderedList") this.runCommand((chain) => chain.toggleOrderedList())
    if (list === "taskList") this.runCommand((chain) => chain.toggleTaskList())
  }

  // The style <select>: value "paragraph" = Normal, "1"-"3" = the heading
  // level. focus() inside runCommand returns the focus the native select
  // interaction moved away from the document, restoring the caret to its
  // stored selection.
  toolbarStyleChange(event) {
    const value = event.currentTarget.value
    if (value === "paragraph") {
      this.runCommand((chain) => chain.setParagraph())
    } else {
      this.runCommand((chain) => chain.setHeading({ level: Number(value) }))
    }
  }

  // Keeps the toolbar in sync with the caret/selection: aria-pressed per
  // mark/list, disabled per what the schema allows HERE (the same
  // editor.can() logic as the floating bar), and the select's value and
  // enabled state. Runs on every transaction (doc or selection) and after
  // every command (runCommand above).
  syncToolbarState() {
    if (!this.editor || !this.hasToolbarTarget) return
    if (this.hasToolbarStyleTarget) {
      this.toolbarStyleTarget.toggleAttribute("disabled", !this.toolbarStyleApplies())
      this.toolbarStyleTarget.value = this.toolbarStyleValue()
    }
    this.toolbarTarget.querySelectorAll("button[data-toolbar-format]").forEach((button) => {
      button.setAttribute("aria-pressed", String(this.formatActive(button.dataset.toolbarFormat)))
      button.toggleAttribute("disabled", !this.formatApplies(button.dataset.toolbarFormat))
    })
    this.toolbarTarget.querySelectorAll("button[data-toolbar-list]").forEach((button) => {
      const list = button.dataset.toolbarList
      const active = this.editor.isActive(list)
      // Inside a cell/callout/code block the schema forbids the lists; the
      // can() answer IS the schema's answer, so no button silently does
      // nothing (same reasoning as formatApplies).
      const applies = {
        bulletList: () => this.editor.can().toggleBulletList(),
        orderedList: () => this.editor.can().toggleOrderedList(),
        taskList: () => this.editor.can().toggleTaskList()
      }[list]
      button.setAttribute("aria-pressed", String(active))
      button.toggleAttribute("disabled", !applies())
    })
  }

  // The style selector changes the block type; a caret inside one of these
  // nodes cannot hold a top-level block of a different kind (the flat list
  // items hold one paragraph, cells/callouts paragraphs only, code blocks
  // plain text), so the selector is disabled there — no option silently
  // does nothing. The caret's ancestor chain is walked like the slash
  // menu's own allow rule (editor/slash_commands.js slashMenuAllowed).
  toolbarStyleApplies() {
    const { $from } = this.editor.state.selection
    for (let depth = $from.depth; depth > 0; depth -= 1) {
      const name = $from.node(depth).type.name
      if (["codeBlock", "tableCell", "tableHeader", "callout", "listItem", "taskItem"].includes(name)) {
        return false
      }
    }
    return true
  }

  // The block under the caret as the select's value: the heading level or
  // Normal (a paragraph — including a list item's own paragraph, where the
  // selector is disabled anyway).
  toolbarStyleValue() {
    for (const level of [1, 2, 3]) {
      if (this.editor.isActive("heading", { level })) return String(level)
    }
    return "paragraph"
  }

  // The titles carry the PLATFORM shortcut hint (Mod resolves to Cmd on
  // macOS and Ctrl elsewhere — same rule as syncTableControlsHint). The
  // aria-labels stay the clean Spanish names; only the titles grow the
  // hint. Server-rendered titles are the no-JS fallback.
  syncToolbarHints() {
    if (!this.hasToolbarTarget) return
    const platform = navigator.userAgentData?.platform || navigator.platform || ""
    const mac = /mac/i.test(platform)
    const hints = {
      bold: ["⌘B", "Ctrl+B"],
      italic: ["⌘I", "Ctrl+I"],
      strike: ["⌘⇧S", "Ctrl+Shift+S"],
      bulletList: ["⌘⇧8", "Ctrl+Shift+8"],
      orderedList: ["⌘⇧7", "Ctrl+Shift+7"],
      taskList: ["⌘⇧9", "Ctrl+Shift+9"]
    }
    this.toolbarTarget.querySelectorAll("button[data-toolbar-format], button[data-toolbar-list]").forEach((button) => {
      const key = button.dataset.toolbarFormat || button.dataset.toolbarList
      const hint = hints[key]?.[mac ? 0 : 1]
      const label = button.getAttribute("aria-label")
      if (hint && label) button.title = `${label} (${hint})`
    })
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

  // --- T5b (S4): the table controls bar -----------------------------------

  // The caret's cell, as { tablePos, tableIndex, row, col, cellPos } (or
  // null when the caret is not inside one). Node IDENTITY (===) walks up
  // from the selection and then counts siblings to reach the indices. The
  // positions are what the bar anchors to and what the Escape dismissal
  // compares — a cell's START does not move while the user types inside
  // it, so "same cellPos" means "same cell".
  caretCellCoords() {
    if (!this.editor) return null
    const { $from } = this.editor.state.selection
    let depth = $from.depth
    while (depth > 0) {
      const name = $from.node(depth).type.name
      if (name === "tableCell" || name === "tableHeader") break
      depth -= 1
    }
    if (depth === 0) return null
    const cell = $from.node(depth)
    const row = $from.node(depth - 1)
    const table = $from.node(depth - 2)
    const doc = this.editor.state.doc
    let tableIndex = 0
    doc.forEach((node, _offset, index) => { if (node === table) tableIndex = index })
    let tablePos = 0
    for (let i = 0; i < tableIndex; i += 1) tablePos += doc.child(i).nodeSize
    let rowIndex = 0
    table.forEach((node, _offset, index) => { if (node === row) rowIndex = index })
    let rowPos = tablePos + 1
    for (let i = 0; i < rowIndex; i += 1) rowPos += table.child(i).nodeSize
    let colIndex = 0
    row.forEach((node, _offset, index) => { if (node === cell) colIndex = index })
    let cellPos = rowPos + 1
    for (let i = 0; i < colIndex; i += 1) cellPos += row.child(i).nodeSize
    return { tablePos, tableIndex, row: rowIndex, col: colIndex, cellPos }
  }

  // Document position of the END of the last paragraph's text inside the
  // cell at (row, col) of the table that is `doc`'s child `tableIndex`:
  // the cell's content start + content size lands right after the last
  // child's text (inside its closing paragraph), so a caret placed there
  // by TextSelection.create is collapsed at the end of the cell's text
  // and the next key typed APPENDS (the standing rule after L14).
  cellContentEndPos(doc, tableIndex, row, col) {
    const table = doc.child(tableIndex)
    if (!table || table.type.name !== "table") return null
    const rowNode = table.child(row)
    if (!rowNode) return null
    const cellNode = rowNode.child(col)
    if (!cellNode) return null
    let pos = 0
    for (let i = 0; i < tableIndex; i += 1) pos += doc.child(i).nodeSize
    pos += 1 // into the table
    for (let i = 0; i < row; i += 1) pos += table.child(i).nodeSize
    pos += 1 // into the row
    for (let i = 0; i < col; i += 1) pos += rowNode.child(i).nodeSize
    return pos + cellNode.content.size
  }

  // T5b: the seven controls. ONE chain() = ONE transaction = ONE undo
  // step; the caret is re-placed INSIDE that same transaction, collapsed
  // at the END of the target cell's text (pinned by
  // spec/system/note_editor_table_controls_spec.rb): the cell where it
  // was for the adds (addRowBefore shifts its row down by one,
  // addColumnBefore shifts its column right by one), the cell now
  // occupying its (row, col) clamped into the remaining table for the
  // deletes. deleteTable keeps Tiptap's own placement EXCEPT for the end
  // of the move: the caret is placed at the END of the paragraph that
  // took the table's place (the document's typing anchor — typing right
  // after the deletion APPENDS to the text below, never prepends; the
  // trailing-paragraph invariant is untouched — TrailingNode keeps
  // holding it).
  tableAction(event) {
    if (!this.editor || !this.pmTextSelection) return
    const action = event.currentTarget.dataset.tableAction
    const coords = this.caretCellCoords()
    if (!coords) return
    this.editor.chain().focus()
      [action]()
      .command(({ tr, dispatch }) => {
        if (!dispatch) return true
        if (action === "deleteTable") {
          // The node now at the table's index is the paragraph below it
          // (the invariant guarantees a paragraph after a table); its
          // content end is where the caret goes.
          const following = tr.doc.child(coords.tableIndex)
          if (following && following.type.name === "paragraph") {
            let pos = 0
            for (let i = 0; i < coords.tableIndex; i += 1) pos += tr.doc.child(i).nodeSize
            pos += 1 + following.content.size
            tr.setSelection(this.pmTextSelection.create(tr.doc, pos))
          }
          return true
        }
        let { row, col } = coords
        if (action === "addRowBefore") row += 1
        if (action === "addColumnBefore") col += 1
        const table = tr.doc.child(coords.tableIndex)
        if (!table || table.type.name !== "table") return true
        row = Math.min(row, table.childCount - 1)
        col = Math.min(col, table.child(row).childCount - 1)
        const pos = this.cellContentEndPos(tr.doc, coords.tableIndex, row, col)
        if (pos != null) tr.setSelection(this.pmTextSelection.create(tr.doc, pos))
        return true
      })
      .run()
  }

  // The bar is visible EXACTLY while the EDITOR has focus, the caret is
  // inside a table cell, the selection is COLLAPSED and the bar is not
  // dismissed (Escape keeps it closed while the caret stays in the SAME
  // cell; any caret move clears the dismissal). The focus rule keeps the
  // bar from showing on page load when the document starts with a table:
  // the initial selection sits inside the first cell without any focus
  // (observed: the bar was visible before the user ever clicked). The
  // collapsed rule keeps the bar from overlapping the floating formatting
  // bar, which floats over a NON-empty text selection inside the table
  // (observed: the bar intercepted the Negrita click in the T5a example).
  // A BLUR transaction (Tiptap dispatches one for every DOM blur) defers
  // the decision by one task: the browser is still moving the focus, the
  // blur event's relatedTarget is sometimes reported as null, and a
  // synchronous hide there killed the Mod-Alt-T focus move (observed:
  // the shortcut left the focus on the editor with the bar hidden). One
  // task later the focus has landed: in the bar → keep it, anywhere else
  // → hide it. Every transaction also re-syncs which controls can apply —
  // see tableControlApplies below.
  syncTableControls(transaction) {
    if (!this.editor || !this.hasTableControlsTarget) return
    const coords = this.caretCellCoords()
    if (!coords) {
      this.tableControlsDismissedCell = null
      this.hideTableControls()
      return
    }
    if (!this.editor.isFocused) {
      if (transaction?.getMeta("blur") == null) {
        this.hideTableControls()
        return
      }
      this.scheduleTableControlsHide()
      return
    }
    if (!this.editor.state.selection.empty) {
      this.hideTableControls()
      return
    }
    if (coords.cellPos === this.tableControlsDismissedCell) {
      this.hideTableControls()
      return
    }
    this.tableControlsTarget.querySelectorAll("button[data-table-action]").forEach((button) => {
      button.toggleAttribute("disabled", !this.tableControlApplies(button.dataset.tableAction, coords))
    })
    this.showTableControls(coords)
  }

  // One-task-later re-check of a blur: the focus is wherever the browser
  // put it by now.
  scheduleTableControlsHide() {
    if (this.tableControlsHideTimer) return
    this.tableControlsHideTimer = setTimeout(() => {
      this.tableControlsHideTimer = null
      if (!this.editor || this.editor.isDestroyed) return
      if (!this.editor.isFocused && !this.tableControlsTarget.contains(document.activeElement)) {
        this.hideTableControls()
      }
    }, 0)
  }

  // Whether the control can apply at the caret's cell. The row/column
  // counts are checked DIRECTLY: prosemirror-tables'
  // can().deleteRow()/deleteColumn() answer true even when the caret's
  // row IS the only row (their guard runs only with a dispatch), and the
  // server requires at least one row/cell — so "Eliminar fila" is
  // disabled on a 1-row table and "Eliminar columna" on a 1-column one
  // ("Eliminar tabla" is the explicit way out). "Agregar fila arriba" is
  // disabled in the FIRST row: the header row is the table's first row by
  // convention and no body row is ever inserted above it.
  tableControlApplies(action, coords) {
    const table = this.editor.state.doc.child(coords.tableIndex)
    if (!table || table.type.name !== "table") return false
    if (action === "addRowBefore" && coords.row === 0) return false
    if (action === "deleteRow" && table.childCount === 1) return false
    if (action === "deleteColumn" && table.child(coords.row).childCount === 1) return false
    return true
  }

  // Anchored to the caret's CELL with floating-ui: anchoring to the whole
  // table dragged the bar off-screen as soon as a tall table's top row
  // scrolled out of view (observed: top -501 with the caret in a visible
  // lower row). Placement "bottom" puts it BELOW the active row — never
  // over the row whose text the user is typing in, and never over the
  // note title above the document; flip() moves it ABOVE the row when
  // there is no room below (a table near the viewport bottom) and
  // shift() clamps both edges inside the viewport. autoUpdate keeps the
  // position through scrolls of the app's inner panel (the anchor is a
  // real element, so its scroll ancestors are observed).
  showTableControls(coords) {
    const cell = this.cellDomAt(coords.cellPos)
    if (!cell) {
      this.hideTableControls()
      return
    }
    if (this.tableControlsAnchor !== cell || !this.positioningStop) {
      this.stopTableControlsPositioning()
      this.tableControlsAnchor = cell
      this.positioningStop = this.floatingUi.autoUpdate(
        cell,
        this.tableControlsTarget,
        () => this.positionTableControls()
      )
    }
    this.tableControlsTarget.style.visibility = "visible"
    this.tableControlsTarget.style.opacity = "1"
    this.positionTableControls()
  }

  positionTableControls() {
    if (!this.tableControlsAnchor || !this.floatingUi) return
    this.floatingUi.computePosition(this.tableControlsAnchor, this.tableControlsTarget, {
      placement: "bottom",
      strategy: "fixed",
      middleware: [
        this.floatingUi.offset(TABLE_BAR_GAP_PX),
        this.floatingUi.flip(),
        this.floatingUi.shift()
      ]
    }).then(({ x, y }) => {
      if (!this.tableControlsAnchor) return
      this.tableControlsTarget.style.left = `${x}px`
      this.tableControlsTarget.style.top = `${y}px`
    })
  }

  hideTableControls() {
    if (this.hasTableControlsTarget) {
      this.tableControlsTarget.style.visibility = "hidden"
      this.tableControlsTarget.style.opacity = "0"
    }
    this.stopTableControlsPositioning()
  }

  stopTableControlsPositioning() {
    if (this.positioningStop) {
      this.positioningStop()
      this.positioningStop = null
    }
    this.tableControlsAnchor = null
  }

  // The caret cell's DOM element (nodeDOM at the cell's start position
  // returns its td/th).
  cellDomAt(cellPos) {
    const node = this.editor.view.nodeDOM(cellPos)
    if (!node || node.nodeType !== 1) return null
    return node.matches("td, th") ? node : null
  }

  // The Mod-Alt-T keyboard path: make the bar visible (a hidden element
  // cannot take the focus), sync its controls and focus the first ENABLED
  // one (plain Tab ordering from there; Enter/Space activate natively).
  // The dismissal for the current cell is CLEARED, so the shortcut also
  // re-opens the bar after Escape in the same cell and over a text
  // selection (where the plain sync would keep it hidden).
  openTableControls() {
    if (!this.editor || !this.hasTableControlsTarget) return
    const coords = this.caretCellCoords()
    if (!coords) return
    this.tableControlsDismissedCell = null
    this.tableControlsTarget.querySelectorAll("button[data-table-action]").forEach((button) => {
      button.toggleAttribute("disabled", !this.tableControlApplies(button.dataset.tableAction, coords))
    })
    this.showTableControls(coords)
    this.tableControlsTarget.querySelector("button[data-table-action]:not([disabled])")?.focus()
  }

  // The hint names the PLATFORM key: Mod resolves to Cmd on macOS and
  // Ctrl elsewhere, and "Mod-Alt-T" is not a key name a user recognises.
  syncTableControlsHint() {
    const platform = navigator.userAgentData?.platform || navigator.platform || ""
    const key = /mac/i.test(platform) ? "⌘⌥T" : "Ctrl+Alt+T"
    const hint = this.tableControlsTarget.querySelector(".note-editor__table-controls-hint")
    if (hint) {
      hint.textContent = `Tabla · ${key}`
      hint.title = `Abrir los controles de tabla con ${key}`
    }
  }

  // Everything not in the server allowlist is off; `false` values fully
  // remove those extensions (no node/mark of that type in the schema), so
  // the browser and the server allowlist can never drift apart. T3 (S4,
  // S6): bulletList, listKeymap and codeBlock are enabled again (the flat
  // ListItem is added separately above; codeBlock keeps Tiptap's own
  // backtick input rule and Mod-Alt-c). V5 (S5): orderedList is enabled
  // again too — StarterKit bundles it (see ClampedOrderedList above);
  // the inline code mark stays off.
  starterKitOptions() {
    return {
      blockquote: false,
      code: false,
      dropcursor: false,
      // D5: the gap cursor is BACK (StarterKit's own): it is the only way
      // to place the caret before/after a table with the arrow keys and
      // type there (a table as the FIRST node must not be a trap). The
      // dropcursor stays off.
      gapcursor: true,
      horizontalRule: false,
      heading: { levels: [1, 2, 3] },
      listItem: false,
      link: false,
      trailingNode: false,
      underline: false
    }
  }

  initialDocument() {
    return this.documentFrom(this.storedDocument())
  }

  // The document as rendered by the server.
  storedDocument() {
    try {
      return JSON.parse(this.bodyValue)
    } catch {
      return EMPTY_DOCUMENT
    }
  }

  // A stored doc with no content (the DB default) is normalized to the
  // one-empty-paragraph shape — see EMPTY_DOCUMENT above.
  documentFrom(parsed) {
    return parsed?.type === "doc" && parsed.content?.length ? parsed : EMPTY_DOCUMENT
  }

  // Trailing debounce + max wait (see DEFAULT_SAVE_* above): every edit
  // restarts the debounce; the max-wait timer starts at the FIRST unsaved
  // edit and is NOT restarted by later ones.
  scheduleSave() {
    if (this.conflicted) return
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.saveDue(), this.debounceMsValue)
    if (!this.maxTimeout) this.maxTimeout = setTimeout(() => this.saveDue(), this.maxWaitMsValue)
  }

  saveDue() {
    this.clearSaveTimers()
    this.save()
  }

  clearSaveTimers() {
    clearTimeout(this.timeout)
    clearTimeout(this.maxTimeout)
    this.timeout = null
    this.maxTimeout = null
  }

  // Debounced save on a live page: normal fetch, ONE at a time. While a
  // save is pending the request is remembered (`queued`) and a single
  // follow-up runs when it finishes, serializing the document at THAT
  // moment, so overlapping requests can never reach the server out of order
  // and the last edit always wins.
  async save(options = {}) {
    if (!this.editor) return
    if (this.saving) {
      this.queued = true
      return
    }
    await this.performSave(this.serializedDocument(), false, options)
  }

  // Fire a pending save right now (disconnect / pagehide / tab hidden).
  // The fetch is STARTED first; only then is the debounce timer cleared —
  // an early teardown must never cancel the flush it just triggered. Also
  // retries after a previously failed save (dirty), so leaving the note
  // never drops the last edit.
  flushPendingSave() {
    if (!this.timeout && !this.maxTimeout && !this.queued && !this.dirty) return
    // Nothing to send before the editor mounts.
    if (!this.editor) return
    const doc = this.serializedDocument()
    const keepalive = new TextEncoder().encode(this.payloadFor(doc)).byteLength < KEEPALIVE_MAX_BYTES
    // Leaving the page: the flush must go out NOW even if a save is pending
    // (it carries the latest document; the queued follow-up is dropped).
    this.queued = false
    this.performSave(doc, keepalive)
    this.clearSaveTimers()
  }

  // `doc` is recorded before the request starts: a flush on leaving cannot
  // count on anything that runs after it.
  async performSave(doc, keepalive, { recovered = false } = {}) {
    if (this.conflicted) return // its text predates the newer one: never send again
    this.saving = true
    record(this.draftKey, doc, this.saved, this.draftSession, this.writer)
    this.setStatus(recovered ? STATUS_RECOVERING : STATUS_SAVING)
    let base = this.saved.base // the one the request under way names
    try {
      let response = await this.sendDocument(doc, keepalive)
      // Most likely a CSRF token from before the last sign in.
      if (response.status === 422) {
        const session = await this.refreshSession()
        if (session === "signed-out") return this.markSignedOut()
        // A newer document sent meanwhile must not be overwritten.
        if (session === "refreshed" && !superseded(this.draftKey, doc)) {
          this.draftSession = currentSession() // signed in again after a sign-out
          record(this.draftKey, doc, this.saved, this.draftSession, this.writer)
          base = this.saved.base
          response = await this.sendDocument(doc, false)
        }
      }
      if (response.status === 401) {
        this.markSignedOut()
      } else if (response.status === 409) {
        await this.refused(response, base)
      } else if (response.ok && !response.redirected) {
        this.markSaved(doc, response.headers)
        this.setStatus(recovered ? STATUS_RECOVERED : STATUS_SAVED)
      } else {
        this.markSaveFailed()
      }
    } catch {
      this.markSaveFailed()
    } finally {
      this.saving = false
      // An edit came due while this save was pending: run the ONE queued
      // follow-up now (unless the page is already being torn down).
      if (this.queued && !this.tornDown) {
        this.queued = false
        this.save()
      }
    }
  }

  // Accept: JSON, so that an expired session answers 401 and not a redirect.
  sendDocument(doc, keepalive) {
    return fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "Accept": "application/json",
        "Content-Type": "application/json",
        "X-CSRF-Token": this.csrfToken()
      },
      body: this.payloadFor(doc),
      ...(keepalive ? { keepalive: true } : {})
    })
  }

  markSaved(doc, headers) {
    this.dirty = false
    const version = Number(headers.get("X-Note-Version"))
    const base = Number(headers.get("X-Note-Body-Version"))
    if (!version) return

    if (version >= this.saved.version) this.saved = { doc, version, base }
    acknowledge(this.draftKey, doc, version, base)
  }

  // The note's body changed elsewhere since this text started from it: nothing
  // was stored, and it is never sent again unless the user says so.
  async refused(response, base) {
    const { body_version: current } = await response.json()
    // A late answer: a newer base was adopted meanwhile, so ask again with it.
    if (base !== this.saved.base) return this.save()

    if (!this.tornDown) {
      // What is on screen, which may be newer than what was sent.
      record(this.draftKey, this.serializedDocument(), this.saved, this.draftSession, this.writer)
    }
    refuse(this.draftKey, current, this.draftSession)
    if (!this.tornDown) return this.showConflict(current)

    // Left meanwhile: say so, unless the note is open again and says it itself.
    if (document.querySelector(`[data-editor-url-value="${this.urlValue}"]`)) return
    notifyNoteConflict(this.draftKey, this.element.querySelector(".note-editor__title")?.textContent.trim())
  }

  showConflict(current) {
    this.conflicted = true
    this.conflictBase = current
    this.clearSaveTimers()
    this.queued = false
    this.dirty = false
    this.resetStatus()
    this.setReadOnly(true)
    if (this.hasConflictTarget) this.conflictTarget.hidden = false
  }

  // The bars run commands whether or not the document is editable.
  setReadOnly(readOnly) {
    this.editor.setEditable(!readOnly, false)
    for (const bar of ["toolbar", "bubbleMenu", "tableControls"]) {
      const name = `${bar[0].toUpperCase()}${bar.slice(1)}`
      if (this[`has${name}Target`]) this[`${bar}Target`].inert = readOnly
    }
    if (readOnly) this.hideTableControls()
  }

  // "Guardar la mía": this text, over the version that refused it.
  keepMine() {
    if (!this.editor || !this.conflicted) return

    this.conflicted = false
    this.saved = { ...this.saved, base: this.conflictBase }
    overwrite(this.draftKey)
    this.conflictTarget.hidden = true
    this.setReadOnly(false)
    this.dirty = true
    this.save()
  }

  // "Usar la versión nueva": the kept text is dropped, only once the newer one
  // can be loaded.
  async useNewer() {
    let response
    try {
      response = await fetch(this.urlValue, { headers: { "Accept": "text/html" }, cache: "no-store" })
    } catch { /* offline: said below */ }
    if (response?.redirected && new URL(response.url).pathname === this.signInUrlValue) return this.markSignedOut()
    if (!response?.ok || response.redirected) return this.setStatus(STATUS_LOAD_FAILED, { error: true })

    discard(this.draftKey)
    this.discarded = true
    window.location.reload()
  }

  // Takes the CSRF token of the note page as served now, only if it is this
  // same user's: "refreshed", "signed-out" or "failed".
  async refreshSession() {
    const page = await freshNotePage(this.urlValue, this.signInUrlValue, this.userIdValue)
    if (typeof page === "string") return page

    page.adoptToken()
    return "refreshed"
  }

  // A failed save keeps the document dirty: the next edit (update event)
  // schedules a retry, the browser `online` event retries immediately,
  // and disconnect flushes it — content is never silently dropped.
  markSaveFailed() {
    if (this.conflicted) return
    this.dirty = true
    this.setStatus(STATUS_FAILED)
  }

  markSignedOut() {
    this.dirty = true
    this.setStatus(STATUS_SIGNED_OUT, { error: true })
    if (!this.hasStatusTarget) return

    const link = document.createElement("a")
    link.href = this.signInUrlValue
    link.textContent = SIGN_IN_LINK
    this.statusTarget.append(link, STATUS_SIGNED_OUT_END)
  }

  setStatus(text, { error = text === STATUS_FAILED } = {}) {
    if (!this.hasStatusTarget) return
    this.statusTarget.textContent = text
    this.statusTarget.hidden = false
    this.statusTarget.classList.toggle("note-editor__save-status--error", error)
  }

  resetStatus() {
    if (!this.hasStatusTarget) return
    this.statusTarget.textContent = ""
    this.statusTarget.hidden = true
    this.statusTarget.classList.remove("note-editor__save-status--error")
  }

  serializedDocument() {
    return serialize(this.editor.getJSON())
  }

  payloadFor(doc) {
    const base = JSON.stringify(this.saved.base ?? null)
    return `{"note":{"body":${doc}},"base_version":${base},"editor_session":"${this.writer}"}`
  }

  bindLifecycle() {
    this.onPageHide = () => this.flushPendingSave()
    this.onVisibilityChange = () => {
      if (document.visibilityState === "hidden") this.flushPendingSave()
      // Back from signing in on another tab, for example.
      else if (this.dirty) this.save()
    }
    this.onOnline = () => {
      if (this.dirty) this.save()
    }
    // Refused text lives in this tab only: closing it would lose it.
    this.onBeforeUnload = (event) => {
      if (!this.conflicted || this.discarded) return

      event.preventDefault()
      event.returnValue = ""
    }
    window.addEventListener("beforeunload", this.onBeforeUnload)
    window.addEventListener("pagehide", this.onPageHide)
    document.addEventListener("visibilitychange", this.onVisibilityChange)
    window.addEventListener("online", this.onOnline)
  }

  unbindLifecycle() {
    window.removeEventListener("pagehide", this.onPageHide)
    document.removeEventListener("visibilitychange", this.onVisibilityChange)
    window.removeEventListener("online", this.onOnline)
    window.removeEventListener("beforeunload", this.onBeforeUnload)
  }

  csrfToken() {
    return document.querySelector('meta[name="csrf-token"]')?.content
  }
}
