// continuous-editor T4 (S6): the `/` slash menu, Confluence-like and
// keyboard driven. Built on the official @tiptap/suggestion plugin
// (vendored, exact version — see config/importmap.rb) so the trigger,
// the query tracking and the Escape/dismiss lifecycle are Tiptap's own.
//
// This module is ONLY imported dynamically by editor_controller.js inside
// its async mount (its pins carry preload: false), so no other page ever
// downloads it or its tiptap/prosemirror dependencies.
//
// Commands: exactly what already exists after T3 (headings 1-3, bullet
// list, checklist, code block) plus "Texto normal" to go back to a
// paragraph, (T5a) "Tabla", and (T6) the four callouts and the emojis
// (`/emoji`) — only Tiptap commands the server allowlist accepts
// (app/models/notes/document.rb).
//
// Behavior contract (each rule pinned by
// spec/system/note_editor_slash_menu_spec.rb):
// - Typing `/` at the start of an empty top-level paragraph or after a
//   space opens the menu at the caret (the plugin's default matcher: the
//   character before `/` must be nothing or whitespace, so `a/b` and
//   `https://x` never trigger); what is typed after `/` filters the list,
//   case- and accent-insensitively, matching a label OR a keyword.
// - ArrowUp/ArrowDown move the active item (wrapping around), Enter runs
//   the active one, Escape closes the menu and leaves the typed text in
//   place (the plugin's own dismissed-range lifecycle: the menu stays
//   closed while the caret stays inside the SAME query — the query may
//   keep growing or shrinking — and re-arms when the caret leaves that
//   query or a new `/` is typed elsewhere), clicking an item runs it
//   (mousedown is cancelled so the click never steals the caret), a click
//   OUTSIDE the editor dismisses it like Escape (exitSuggestion, since the
//   plugin's own outside-click dismiss only works through its mount
//   helper, which this renderer does not use), and the menu closes when
//   nothing matches or the caret leaves the query.
// - Running a command first deletes the `/query` range, then CONVERTS THE
//   CURRENT BLOCK (T4b): inside a list/checklist item the item is lifted
//   out of its FLAT list first, a heading becomes a paragraph when the
//   target needs one, and the target is applied with "set" semantics —
//   the text the user typed stays (see convertBlock below).
// - The menu opens inside headings and list/checklist items too (T4b,
//   owner decision) — `allow` rejects ONLY a code block: the caret's
//   ancestor chain must contain no codeBlock (the trigger rule itself is
//   unchanged: the character before `/` must be nothing or whitespace, so
//   `a/b` and `https://x` never trigger).
// - Accessibility: role="listbox" with role="option" items, the active
//   item carries aria-selected="true", the editor surface (.ProseMirror)
//   gets aria-expanded/aria-controls/aria-activedescendant while the menu
//   is open, the active item scrolls into view, and Tab is NOT intercepted
//   (no trap — every other key falls through untouched).
import { Extension } from "@tiptap/core"
import { Suggestion, exitSuggestion } from "@tiptap/suggestion"
import { autoUpdate, computePosition, flip, offset, shift } from "@floating-ui/dom"
import { CALLOUT_DEFAULT_EMOJI } from "editor/callout"

const SLASH_COMMANDS = [
  { label: "Título 1", keywords: ["h1", "titulo", "encabezado"], target: { type: "heading", level: 1 } },
  { label: "Título 2", keywords: ["h2", "titulo", "encabezado"], target: { type: "heading", level: 2 } },
  { label: "Título 3", keywords: ["h3", "titulo", "encabezado"], target: { type: "heading", level: 3 } },
  { label: "Lista con viñetas", keywords: ["lista", "vinetas", "bullet"], target: { type: "bulletList" } },
  // V5 (S5): the numbered list, next to the bullet one.
  { label: "Lista numerada", keywords: ["numerada", "numerica", "ordenada", "1."], target: { type: "orderedList" } },
  { label: "Lista de tareas", keywords: ["tareas", "checklist", "todo"], target: { type: "taskList" } },
  { label: "Bloque de código", keywords: ["code", "codigo"], target: { type: "codeBlock" } },
  { label: "Tabla", keywords: ["tabla", "table", "filas", "columnas"], target: { type: "table" } },
  // T6 (S4): colored callouts — one command per status.
  { label: "Nota informativa", keywords: ["info", "informacion", "nota", "callout"], target: { type: "callout", variant: "info" } },
  { label: "Nota de éxito", keywords: ["exito", "success", "nota", "callout"], target: { type: "callout", variant: "exito" } },
  { label: "Nota de advertencia", keywords: ["advertencia", "warning", "nota", "callout"], target: { type: "callout", variant: "advertencia" } },
  { label: "Nota de error", keywords: ["error", "nota", "callout"], target: { type: "callout", variant: "error" } },
  { label: "Texto normal", keywords: ["texto", "parrafo", "normal"], target: { type: "paragraph" } }
]

// T6 (S4): `/emoji` — a curated set of emojis inserted as plain text at the
// caret (so they are searchable text, and the server sees ordinary `text`
// nodes). They are offered ONLY once something is typed after the `/`
// ("/emoji" lists them all, "/fuego" finds one), so the bare `/` menu stays
// the short list of block commands.
const EMOJIS = [
  ["\u{1F600}", "Sonrisa", ["sonrisa", "feliz", "smile"]],
  ["\u{1F44D}", "Pulgar arriba", ["pulgar", "ok", "bien", "like"]],
  ["\u{1F389}", "Celebración", ["celebracion", "fiesta", "party"]],
  ["\u{1F525}", "Fuego", ["fuego", "fire", "urgente"]],
  ["\u{1F680}", "Cohete", ["cohete", "lanzamiento", "rocket"]],
  ["\u{1F4A1}", "Idea", ["idea", "bombilla"]],
  ["\u{2B50}", "Estrella", ["estrella", "star", "favorito"]],
  ["\u{2764}\u{FE0F}", "Corazón", ["corazon", "heart", "amor"]],
  ["\u{2705}", "Hecho", ["hecho", "check", "listo"]],
  ["\u{274C}", "Cruz", ["cruz", "no", "cancelado"]],
  ["\u{26A0}\u{FE0F}", "Atención", ["atencion", "cuidado", "warning"]],
  ["\u{2753}", "Pregunta", ["pregunta", "duda", "question"]],
  ["\u{1F4CC}", "Chincheta", ["chincheta", "pin", "fijado"]],
  ["\u{1F4C5}", "Calendario", ["calendario", "fecha", "calendar"]],
  ["\u{1F41B}", "Bug", ["bug", "insecto", "error"]],
  ["\u{1F512}", "Candado", ["candado", "seguridad", "lock"]]
].map(([char, name, keywords]) => ({
  label: `${char} ${name}`,
  keywords: ["emoji", ...keywords],
  target: { type: "emoji", char }
}))

const MENU_ID = "note-slash-menu"
const MENU_LABEL = "Comandos"
const PLACEMENT = "bottom-start"
const PLACEMENT_GAP_PX = 4
// Floor for the viewport-driven max-height (the size middleware clamps the
// list to whatever fits; below this the list scrolls instead).
const MENU_MIN_MAX_HEIGHT = 120

// Case- and accent-insensitive substring match against the label and the
// keywords ("vinetas" finds "viñetas", "h2" finds its keyword).
const normalize = (text) => text.toLowerCase().normalize("NFD").replace(/\p{Diacritic}/gu, "")

function filterCommands(query) {
  const needle = normalize(query.trim())
  if (!needle) return SLASH_COMMANDS
  return [...SLASH_COMMANDS, ...EMOJIS].filter((command) => normalize(command.label).includes(needle) ||
    command.keywords.some((keyword) => normalize(keyword).includes(needle)))
}

// T4b (owner decision): the menu now also opens inside headings and
// list/checklist items — the command CONVERTS the block the caret is in.
// It still never opens inside a code block (its conversions do not apply
// there) and, T5a, never inside a table cell (the cell content is
// paragraph-only, so no command can apply there; `/tabla` is likewise not
// offered where it cannot apply). The trigger rule itself is the plugin's
// default matcher (unchanged): the character before `/` must be nothing or
// whitespace, so `a/b` and `https://x` never trigger.
function slashMenuAllowed({ state }) {
  const { $from } = state.selection
  for (let depth = $from.depth; depth > 0; depth -= 1) {
    const name = $from.node(depth).type.name
    if (name === "codeBlock" || name === "tableCell" || name === "tableHeader") return false
  }
  return true
}

// T4b: running a command CONVERTS THE CURRENT BLOCK, keeping the text the
// user already typed in it. Order: delete the /query first, then
// normalize, then apply the target — with "set" semantics, never toggles
// that would undo (/h2 in a level-1 heading makes it level 2, in a
// level-2 heading it keeps it; /lista in a bullet item changes nothing).
// Inside a list/checklist item the item is first lifted out of its FLAT
// list (`liftListItem` splits the list in two when the item is in the
// middle, which is valid), and a heading becomes a paragraph first when
// the target needs one. A code block target needs NO mark strip of its
// own: the codeBlock node declares `marks: ''`, so setCodeBlock drops
// every mark from the converted text itself (the server rejects marks
// inside a codeBlock, app/models/notes/document.rb) AND keeps the caret
// collapsed at the end — an explicit strip over a selected range would
// leave the WHOLE block selected, so the next key typed replaced the
// user's text (regression pinned by the typing-after examples in
// note_editor_slash_menu_spec.rb).
// T5a (S4): inserts a 3 columns x 3 rows table whose first row is header
// cells (Tiptap's own `insertTable` command with its defaults: the caret
// ends collapsed inside the first cell — its command already sets the
// selection there, verified by the caret assertions in
// note_editor_tables_spec.rb). Placement: the current block is REPLACED
// when it is empty, otherwise the table goes AFTER the block at the top
// level (a heading keeps its text above; with a non-empty block the caret
// is first moved to the block's END so a mid-text `/query` never splits
// the text). Nothing is ever DELETED around the insertion (D4: the user's
// own empty paragraphs stay); the empty paragraph below the table is the
// document's INVARIANT, kept by the limited TrailingNode extension
// (editor_controller.js) whenever a change would leave a table last, so
// the insertion needs no cleanup of its own and Mod-z still removes the
// whole insertion in a single undo step.
function insertTabla(editor) {
  const { $from } = editor.state.selection
  // Text stays ABOVE the table: place the caret at the block's end first.
  if ($from.parent.content.size > 0) editor.commands.setTextSelection($from.after() - 1)

  editor.chain().focus().insertTable({ rows: 3, cols: 3, withHeaderRow: true }).run()
}

function convertBlock(editor, range, target) {
  // The plugin's range is pre-transaction, so the deletion runs alone.
  editor.chain().focus().deleteRange(range).run()

  // T6: an emoji is plain text at the caret; nothing is converted.
  if (target.type === "emoji") return editor.chain().focus().insertContent(target.char).run()

  // T6: a callout holds paragraphs only, so every other target first
  // leaves it (the block moves out, splitting the callout when it sits in
  // the middle) and is then applied at the top level; a callout target
  // inside a callout just re-colors it (set semantics, like the lists).
  const inCallout = (() => {
    const { $from: caret } = editor.state.selection
    for (let depth = caret.depth; depth > 0; depth -= 1) if (caret.node(depth).type.name === "callout") return true
    return false
  })()
  if (inCallout && target.type !== "callout") editor.chain().focus().lift("callout").run()

  const { $from } = editor.state.selection
  const parentName = $from.parent.type.name
  const grandparentName = $from.node($from.depth - 1).type.name
  const item = ["listItem", "taskItem"].includes(grandparentName) ? grandparentName : null
  // V5 (S5): the type of the list the caret's item belongs to — bullet and
  // ordered share the SAME item node, so "already the target list" must
  // compare the LIST, not just the item.
  const listName = item === "listItem" ? $from.node($from.depth - 2).type.name : null

  let chain = editor.chain().focus()
  // Already the target list: set semantics — nothing else to change.
  if (target.type === "bulletList" && listName === "bulletList") return chain.run()
  if (target.type === "orderedList" && listName === "orderedList") return chain.run()
  if (target.type === "taskList" && item === "taskItem") return chain.run()
  if (item) chain = chain.liftListItem(item)

  switch (target.type) {
    case "heading":
      chain.setHeading({ level: target.level }).run()
      break
    case "paragraph":
      // After a lift the block already IS a paragraph; only a heading
      // needs converting down.
      if (parentName === "heading") chain.setParagraph().run()
      else chain.run()
      break
    case "bulletList":
    case "taskList":
    case "orderedList":
      // wrapInList builds the item the schema requires around the block
      // (a plain wrapIn could not put a paragraph into a taskList).
      if (parentName === "heading") chain.setParagraph()
      chain.wrapInList(target.type).run()
      break
    case "codeBlock":
      chain.setCodeBlock().run()
      break
    case "callout": {
      const attrs = { variant: target.variant, emoji: CALLOUT_DEFAULT_EMOJI[target.variant] }
      if (inCallout) {
        chain.updateAttributes("callout", attrs).run()
        break
      }
      // A heading becomes a paragraph first (the callout holds paragraphs).
      if (parentName === "heading") chain.setParagraph()
      chain.wrapIn("callout", attrs).run()
      break
    }
    case "table":
      // Lift the item first so the table is inserted at the TOP level.
      if (item) chain.liftListItem(item).run()
      insertTabla(editor)
      break
  }
}

// The suggestion renderer: builds the DOM menu, keeps the ARIA contract in
// sync and positions the popup with floating-ui over a virtual element
// built from the suggestion's clientRect (the decoration around the query).
function slashMenuRenderer() {
  let props = null
  let menu = null
  let stopPositioning = null
  let activeIndex = 0

  const editorDom = () => props?.editor?.view?.dom

  // Caret rect: the plugin hands the decoration's clientRect as a FUNCTION
  // (it re-reads the decoration's bounding box on every call); fall back to
  // the caret coords when the decoration is not rendered yet.
  const referenceRect = () => {
    const candidate = props?.clientRect
    const rect = typeof candidate === "function" ? candidate() : candidate
    if (rect) return rect
    const dom = editorDom()
    if (!dom || !props) return null
    return props.editor.view.coordsAtPos(props.range.from)
  }

  const position = () => {
    if (!menu || !props) return
    computePosition({ getBoundingClientRect: referenceRect, contextElement: editorDom() }, menu, {
      placement: PLACEMENT,
      strategy: "fixed",
      middleware: [offset(PLACEMENT_GAP_PX), flip(), shift()]
    }).then(({ x, y }) => {
      if (!menu) return
      menu.style.left = `${x}px`
      menu.style.top = `${y}px`
      // Clamp the list to the viewport ourselves: flip picks the roomiest
      // side and shift keeps it on screen; the height budget is whatever is
      // left between the anchor and the viewport edge (with a floor, the
      // list scrolls inside).
      const anchor = referenceRect()
      if (anchor) {
        const below = window.innerHeight - anchor.bottom - PLACEMENT_GAP_PX
        const above = anchor.top - PLACEMENT_GAP_PX
        menu.style.maxHeight = `${Math.max(MENU_MIN_MAX_HEIGHT, below, above)}px`
      }
    })
  }

  const setEditorAria = () => {
    const dom = editorDom()
    if (!dom) return
    dom.setAttribute("aria-expanded", "true")
    dom.setAttribute("aria-controls", MENU_ID)
    dom.setAttribute("aria-activedescendant", optionId(activeIndex))
  }

  const clearEditorAria = () => {
    const dom = editorDom()
    dom?.removeAttribute("aria-expanded")
    dom?.removeAttribute("aria-controls")
    dom?.removeAttribute("aria-activedescendant")
  }

  const optionId = (index) => `${MENU_ID}-option-${index}`

  // Renders/replaces the option elements and marks the active one.
  const renderOptions = () => {
    menu.textContent = ""
    props.items.forEach((item, index) => {
      const option = document.createElement("div")
      option.id = optionId(index)
      option.className = "note-editor__slash-option"
      option.setAttribute("role", "option")
      option.setAttribute("aria-selected", String(index === activeIndex))
      option.dataset.index = String(index)
      option.textContent = item.label
      menu.appendChild(option)
    })
    setEditorAria()
    menu.children[activeIndex]?.scrollIntoView({ block: "nearest" })
  }

  const destroy = () => {
    stopPositioning?.()
    stopPositioning = null
    menu?.remove()
    menu = null
    if (onOutsideMousedown) {
      document.removeEventListener("mousedown", onOutsideMousedown, true)
      onOutsideMousedown = null
    }
    clearEditorAria()
    props = null
  }

  // Outside click = Escape (same dismissed-range semantics: the query text
  // stays and the menu stays closed while the caret remains in it).
  // exitSuggestion needs the view, so it is resolved before destroy().
  const dismissFromOutside = () => {
    const view = props?.editor?.view
    if (view) exitSuggestion(view)
    destroy()
  }

  let onOutsideMousedown = null

  // Deletes the /query text first (command is pre-bound to the range), then
  // applies the item's own command; destroying first makes the click/Enter
  // path idempotent and tears the menu down before the plugin exit cycle.
  const run = (index) => {
    const { command, items } = props
    destroy()
    command(items[index])
  }

  const buildMenu = () => {
    menu = document.createElement("div")
    menu.id = MENU_ID
    menu.className = "note-editor__slash-menu"
    menu.setAttribute("role", "listbox")
    menu.setAttribute("aria-label", MENU_LABEL)
    // position: fixed inline as a safety net — the stylesheet is the
    // source of truth, but the popup must never fall back to static flow
    // if the stylesheet failed to load.
    menu.style.position = "fixed"
    // Pressing an item must not move the caret or blur the editor.
    menu.addEventListener("mousedown", (event) => event.preventDefault())
    menu.addEventListener("click", (event) => {
      const option = event.target.closest('[role="option"]')
      if (option) run(Number(option.dataset.index))
    })
    document.body.appendChild(menu)
    // A mousedown outside the menu and outside the editor dismisses the
    // menu (capture so it wins over any other handler); clicks inside the
    // editor are left to the plugin's own caret-leave rule.
    onOutsideMousedown = (event) => {
      if (!menu || !props) return
      if (!(event.target instanceof Node)) return
      if (menu.contains(event.target)) return
      if (editorDom()?.contains(event.target)) return
      dismissFromOutside()
    }
    document.addEventListener("mousedown", onOutsideMousedown, true)
    // autoUpdate keeps the popup anchored over the caret through scrolls
    // (the virtual reference carries contextElement = the editor DOM, so
    // its scroll ancestors — the inner .main-panel — are observed) and
    // resizes while the menu is open.
    stopPositioning = autoUpdate({ getBoundingClientRect: referenceRect, contextElement: editorDom() }, menu, position)
    position()
  }

  return {
    onStart(next) { renderMenu(next) },
    onUpdate(next) { renderMenu(next) },
    onExit() { destroy() },
    onKeyDown({ event }) {
      if (!menu || !props?.items.length) return false
      switch (event.key) {
        case "ArrowDown":
          moveActive(1)
          return true
        case "ArrowUp":
          moveActive(-1)
          return true
        case "Enter":
          run(activeIndex)
          return true
        default:
          return false // Escape is the plugin's own exit; Tab must not trap
      }
    }
  }

  function moveActive(step) {
    const count = props.items.length
    activeIndex = (activeIndex + step + count) % count
    menu.querySelectorAll('[role="option"]').forEach((option, index) => {
      option.setAttribute("aria-selected", String(index === activeIndex))
    })
    const active = menu.children[activeIndex]
    active?.scrollIntoView({ block: "nearest" })
    setEditorAria()
  }

  function renderMenu(next) {
    props = next
    // While the plugin's item fetch is in flight it hands over EMPTY items
    // (initialItems default); rendering that would flicker the menu away
    // and back on every keystroke/arrow — keep the last rendered state
    // until the real items for the new query arrive.
    if (props.loading) return
    // Nothing matches: the menu closes (the plugin stays armed for a new
    // `/` and recreates it if the query matches again).
    if (!props.items.length) { destroy(); return }
    if (!menu) buildMenu()
    activeIndex = 0
    renderOptions()
  }
}

const SlashCommands = Extension.create({
  name: "slashCommands",
  addProseMirrorPlugins() {
    return [
      Suggestion({
        editor: this.editor,
        // pluginKey omitted: the plugin's default SuggestionPluginKey instance
        // (this plugin does not wrap a string into a PluginKey, unlike
        // bubble-menu — a plain string would crash its own decoration prop).
        char: "/",
        // No visible highlight: keep the query decoration unstyled.
        decorationClass: "note-editor__slash-query",
        items: ({ query }) => filterCommands(query),
        allow: slashMenuAllowed,
        // Escape/outside-click stickiness is the plugin's OWN default: its
        // dismissed-range rule keeps the menu closed while the current
        // match starts at the same `/` as the dismissed query (the query
        // may grow or shrink) and re-arms for a match that starts
        // elsewhere or when the caret leaves the query (no match clears
        // the dismissal). A custom shouldResetDismissed was tried and
        // REMOVED: its callback receives the dismissed range as `range`
        // plus {editor, state, match, transaction, allowSpaces} — there is
        // no `dismissedRange` key, so any callback that reads it always
        // resets and Escape stops sticking.
        // First delete the /query text, then convert the current block to
        // the command's target (convertBlock above).
        command: ({ editor, range, props }) => convertBlock(editor, range, props.target),
        render: slashMenuRenderer
      })
    ]
  }
})

export default SlashCommands
