// continuous-editor T6 (S4): the colored callout block (a full-width panel
// with an emoji that remarks a status) — info, exito, advertencia, error.
// It is a plain Tiptap node built on @tiptap/core (already vendored); no
// extra package is needed. Like the other editor modules it is ONLY
// imported dynamically by editor_controller.js, so no other page loads it.
//
// Stored shape (mirrored by Notes::Document, app/models/notes/document.rb,
// guarded by the schema allowlist spec): a `callout` node holding one or
// more paragraphs with attrs EXACTLY {variant, emoji} — variant one of the
// four statuses, emoji null or a 1..2 character string. Both attrs are
// clamped on the paste path (parseHTML) so pasted HTML can never produce a
// shape the server would reject; the server stays strict.
import { Node, mergeAttributes } from "@tiptap/core"

export const CALLOUT_VARIANTS = ["info", "exito", "advertencia", "error"]

// Default pictogram per variant (the "emoji" attr starts as this).
export const CALLOUT_DEFAULT_EMOJI = {
  info: "\u2139\uFE0F",
  exito: "\u2705",
  advertencia: "\u26A0\uFE0F",
  error: "\u274C"
}

const CALLOUT_LABELS = {
  info: "Nota informativa",
  exito: "Nota de éxito",
  advertencia: "Nota de advertencia",
  error: "Nota de error"
}

const MAX_EMOJI_LENGTH = 2

// Ruby's String#length counts code points, so does Array.from().length.
function clampEmoji(value) {
  if (typeof value !== "string") return null
  const length = Array.from(value).length
  return length >= 1 && length <= MAX_EMOJI_LENGTH ? value : null
}

function clampVariant(value) {
  return CALLOUT_VARIANTS.includes(value) ? value : "info"
}

const Callout = Node.create({
  name: "callout",
  group: "block",
  content: "paragraph+",
  defining: true,

  addAttributes() {
    return {
      variant: {
        default: "info",
        parseHTML: (element) => clampVariant(element.getAttribute("data-variant")),
        renderHTML: (attrs) => ({ "data-variant": clampVariant(attrs.variant) })
      },
      emoji: {
        default: null,
        parseHTML: (element) => clampEmoji(element.getAttribute("data-emoji")),
        renderHTML: (attrs) => (clampEmoji(attrs.emoji) ? { "data-emoji": attrs.emoji } : {})
      }
    }
  },

  parseHTML() {
    return [{ tag: "div[data-callout]" }]
  },

  renderHTML({ node, HTMLAttributes }) {
    return [
      "div",
      mergeAttributes(HTMLAttributes, {
        "data-callout": "",
        role: "note",
        "aria-label": CALLOUT_LABELS[clampVariant(node.attrs.variant)]
      }),
      0
    ]
  }
})

export default Callout
