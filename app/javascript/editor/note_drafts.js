// The copy of a note's document that the browser keeps so that the text survives
// what the server may not have seen yet: a page rendered before the save on
// leaving landed, a failed save, a reload or an expired session.
//
// One draft per user and note, in sessionStorage (this tab only):
//   latest    the last document this tab sent
//   saved     the document the server is known to hold, at `version`
//   sent      fingerprints of the documents sent whose answer has not arrived
//   version   the note's version (updated_at in microseconds) of `saved`
//   base      the body version of `saved`: what a save of `latest` starts from
//   writer    the editor that sent `latest` (Notes::BodyWrite on the server)
//   conflict  the body version that refused `latest`, until the user chooses
// Documents are canonical JSON strings (see serialize), so they can be compared
// with what the server renders back from jsonb, whose key order differs.
//
// The server decides what a conflict is (it answers 409). Here, a server document
// this tab neither sent nor knew, at a newer version, wins and the draft is
// dropped, unless it holds body text the server never took: that is a conflict.
// A title (editor/title_saves.js) has no body version and is always dropped.
//
// Memory is the first place read and storage only outlives a page load, so a
// full or disabled storage never breaks the editor.

const PREFIX = "dtl.note-draft.v1."
const SIGNED_OUT_KEY = "dtl.note-draft.signed-out.v1"

const memory = new Map()
let session = 0

// Changes when the user signs out: an editor mounted before that must not
// write its text back until it sees the user signed in again.
export const currentSession = () => session

export const draftKey = (userId, noteUrl) => `${PREFIX}${userId}.${noteUrl}`

// Names one editor. getRandomValues, unlike randomUUID, works over plain HTTP.
export const newWriter = () =>
  Array.from(crypto.getRandomValues(new Uint8Array(16)), (byte) => byte.toString(16).padStart(2, "0")).join("")

export function serialize(document) {
  return JSON.stringify(document, (_key, value) => {
    if (!value || typeof value !== "object" || Array.isArray(value)) return value
    return Object.fromEntries(Object.keys(value).sort().map((key) => [key, value[key]]))
  })
}

// What an editor mounting with `server` ({ doc, version, base }, as rendered)
// must show: { doc, saved }, where `doc` differing from `saved.doc` means
// unsaved. `conflict`, if any, is the version that refused it, and `writer` the
// editor to go on as while a save of its may still arrive.
export function restore(key, server) {
  const draft = read(key)
  if (!draft) return { doc: server.doc, saved: server }

  if (server.version > draft.version) {
    // Somebody wrote after the version this draft knows. It was this tab (or
    // only the title changed) if the document is one of these.
    if (known(draft, server.doc) && !(draft.conflict && server.doc !== draft.latest)) {
      advance(draft, server.doc, server.version, server.base)
    } else if (server.base !== undefined && (draft.conflict || draft.latest !== draft.saved)) {
      draft.conflict = server.base
    } else {
      remove(key)
      return { doc: server.doc, saved: server }
    }
    write(key, draft)
  }
  // Otherwise the server has nothing newer than what the draft knows: the page
  // was rendered before the last save, or that save never arrived.
  return {
    doc: draft.latest,
    saved: { doc: draft.saved, version: draft.version, base: draft.base ?? server.base },
    writer: draft.sent.length ? draft.writer : undefined,
    conflict: draft.conflict ? Math.max(draft.conflict, server.base) : undefined
  }
}

// `doc` is about to be sent; `saved` is what the editor knows the server holds.
export function record(key, doc, saved, editorSession, writer) {
  if (editorSession !== session) return

  const draft = read(key) || { saved: saved.doc, version: saved.version, base: saved.base, sent: [] }
  draft.latest = doc
  draft.writer = writer
  // Never trimmed: any unanswered save may be the one the server committed.
  const sent = fingerprint(doc)
  draft.sent = [...draft.sent.filter((other) => other !== sent), sent]
  write(key, draft)
}

export function acknowledge(key, doc, version, base) {
  const draft = read(key)
  if (!draft || version < draft.version) return

  advance(draft, doc, version, base)
  write(key, draft)
}

// The server refused `latest`: it holds the body version `current` now.
export function refuse(key, current, editorSession) {
  const draft = read(key)
  if (!draft || editorSession !== session) return

  draft.conflict = current
  write(key, draft)
}

// The user chose to send `latest` over the newer version.
export function overwrite(key) {
  const draft = read(key)
  if (!draft) return

  delete draft.conflict
  write(key, draft)
}

// The user chose the newer version.
export function discard(key) {
  remove(key)
}

// Whether a later document than `doc` has been sent meanwhile.
export function superseded(key, doc) {
  const latest = read(key)?.latest
  return latest !== undefined && latest !== doc
}

// Whether `server` holds newer text this tab did not write; it then becomes the draft.
export function writtenElsewhere(key, saved, server) {
  const draft = read(key) || { saved: saved.doc, sent: [] }
  if (server.version <= saved.version || server.doc === saved.doc || known(draft, server.doc)) return false

  write(key, { latest: server.doc, saved: server.doc, version: server.version, sent: [] })
  return true
}

export function signOut() {
  session += 1
  forgetAll()
  // Tells the other tabs, through their `storage` event below.
  try {
    localStorage.setItem(SIGNED_OUT_KEY, String(Date.now()))
  } catch { /* blocked storage must never break signing out */ }
}

// A different user's drafts must never be around.
export function forgetOtherUsers(userId) {
  forgetWhere((key) => !key.startsWith(`${PREFIX}${userId}.`))
}

function forgetAll() {
  forgetWhere(() => true)
}

function forgetWhere(matches) {
  for (const key of memory.keys()) {
    if (matches(key)) memory.delete(key)
  }
  try {
    Object.keys(sessionStorage)
      .filter((key) => key.startsWith(PREFIX) && matches(key))
      .forEach((key) => sessionStorage.removeItem(key))
  } catch { /* storage disabled: nothing was stored */ }
}

// The server holds `doc` at `version`; the saves sent up to it are settled.
function advance(draft, doc, version, base) {
  draft.saved = doc
  draft.version = version
  draft.base = base
  delete draft.conflict
  const index = draft.sent.lastIndexOf(fingerprint(doc))
  if (index >= 0) draft.sent = draft.sent.slice(index + 1)
}

function known(draft, doc) {
  return doc === draft.saved || doc === draft.latest || draft.sent.includes(fingerprint(doc))
}

// FNV-1a: `sent` holds a number per save, not a document.
function fingerprint(doc) {
  let hash = 0x811c9dc5
  for (let i = 0; i < doc.length; i += 1) hash = Math.imul(hash ^ doc.charCodeAt(i), 0x01000193)
  return hash >>> 0
}

function read(key) {
  if (memory.has(key)) return memory.get(key)

  try {
    const draft = JSON.parse(sessionStorage.getItem(key))
    if (draft) memory.set(key, draft)
    return draft
  } catch {
    return null
  }
}

function write(key, draft) {
  memory.set(key, draft)
  try {
    sessionStorage.setItem(key, JSON.stringify(draft))
  } catch {
    // Quota or disabled storage: better no stored copy than an outdated one.
    try {
      sessionStorage.removeItem(key)
    } catch { /* storage disabled */ }
  }
}

function remove(key) {
  memory.delete(key)
  try {
    sessionStorage.removeItem(key)
  } catch { /* storage disabled */ }
}

window.addEventListener("storage", (event) => {
  if (event.key !== SIGNED_OUT_KEY) return
  session += 1
  forgetAll()
})
