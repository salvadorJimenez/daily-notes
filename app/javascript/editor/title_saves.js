// Saving note titles (odd/tasks/data-loss-audit.md, B1-B4 and H3). It outlives
// the title field, so that a queued or failed save does not depend on the note
// still being on screen.
//
// One save per note at a time and only the latest title waits behind it, so the
// server gets them in order. Sent with fetch, never as a form submit, which
// would cancel a Turbo visit under way. The unconfirmed title is kept like the
// note's text (editor/note_drafts.js), with the same rule: a title written
// elsewhere, at a newer version, wins.
import { acknowledge, currentSession, draftKey, record, restore, writtenElsewhere } from "editor/note_drafts"
import { freshNotePage } from "editor/session"

// A keepalive request survives the page; browsers cap its body around 64 KB.
const KEEPALIVE_MAX_LENGTH = 16 * 1024

const titles = new Map()

export function titleOf(userId, noteUrl) {
  const key = draftKey(userId, `${noteUrl}#title`)
  if (!titles.has(key)) titles.set(key, new NoteTitle(key, userId, noteUrl))
  return titles.get(key)
}

class NoteTitle {
  constructor(key, userId, url) {
    Object.assign(this, { key, userId, url })
    this.sending = null
    this.unconfirmed = new Set() // sent, and the server may hold any of them
    this.problem = null // "failed", "signed-out" or "conflict"
    this.listener = null // the title field on screen
  }

  // The title a field rendered with `server` ({ doc, version }) must show.
  open(signInUrl, server) {
    const view = restore(this.key, server)
    this.signInUrl = signInUrl
    this.session = currentSession()
    this.saved = view.saved
    this.latest = view.doc
    if (this.latest === this.saved.doc) this.problem = null
    return this.latest
  }

  // The server now holds `server`, written by another request of this page. It
  // replaces what waits here when `untouched`: the field was not typed in since.
  rebase(server, untouched) {
    if (server.version < this.saved.version) return

    if (untouched || this.latest === this.saved.doc) this.latest = server.doc
    if (untouched) this.problem = null
    this.saved = server
  }

  get unsettled() {
    return this.latest !== this.saved.doc || this.problem !== null
  }

  // Whether the server is known to hold `value`, with nothing on its way.
  stored(value) {
    return value === this.latest && this.sending === null && !this.unsettled
  }

  // The field's title. A blank one is never saved.
  save(value) {
    if (value.trim() === "") return
    if (value === this.latest && (this.sending !== null || !this.unsettled)) return

    this.latest = value
    this.pump()
  }

  retry() {
    if (this.unsettled) this.pump()
  }

  // The page is going away: nothing queued would run, so the latest goes now.
  flush() {
    if (this.sending === null) return this.retry()
    if (this.sending === this.latest || this.problem === "conflict") return

    this.sending = this.latest
    this.send(this.latest).catch(() => {})
  }

  async pump() {
    // Its text predates the newer one: never send it.
    if (this.problem === "conflict") return
    // Recorded before anything else: a reload shows it even if never sent.
    this.remember()
    if (this.sending !== null) return

    const value = this.latest
    this.sending = value
    try {
      this.problem = await this.deliver(value)
    } catch {
      this.problem = "failed"
    }
    this.sending = null
    this.listener?.(this.problem ? null : value)
    if (this.latest !== value) this.pump()
  }

  remember() {
    record(this.key, this.latest, this.saved, this.session)
  }

  // null once the server holds `value`, else the problem.
  async deliver(value) {
    let response = await this.send(value)
    // Most likely a CSRF token from before the last sign in.
    if (response.status === 422) {
      const problem = await this.refreshSession()
      if (problem) return problem
      response = await this.send(value)
    }
    if (response.status === 401) return "signed-out"
    if (response.status === 409) return "conflict" // written elsewhere: never resent
    if (!response.ok || response.redirected) return "failed"

    const version = Number(response.headers.get("X-Note-Version"))
    if (version >= this.saved.version) this.saved = { doc: value, version }
    acknowledge(this.key, value, version)
    this.unconfirmed.clear()
    await this.renderSidebarRow(response)
    return null
  }

  // Accept: JSON, so that an expired session answers 401 and not a redirect.
  send(value) {
    const expected = [this.saved.doc, ...this.unconfirmed]
    const body = JSON.stringify({ note: { title: value }, expected_titles: expected })
    this.unconfirmed.add(value)
    return fetch(this.url, {
      method: "PATCH",
      headers: {
        "Accept": "application/json",
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body,
      keepalive: body.length < KEEPALIVE_MAX_LENGTH
    })
  }

  async refreshSession() {
    const page = await freshNotePage(this.url, this.signInUrl, this.userId)
    if (typeof page === "string") return page

    const { autosaveTitleValue, autosaveVersionValue } = page.note.querySelector('[data-controller~="autosave"]').dataset
    const server = { doc: autosaveTitleValue, version: Number(autosaveVersionValue) }
    // Written elsewhere while the token was stale: resending would overwrite it.
    if (writtenElsewhere(this.key, this.saved, server)) return "conflict"

    page.adoptToken()
    this.session = currentSession() // signed in again after a sign-out
    this.remember()
    return null
  }

  // Only the sidebar row: the heading is the field's to update, and a replaced
  // one would lose what is being typed.
  async renderSidebarRow(response) {
    if (!response.headers.get("Content-Type")?.includes("turbo-stream")) return

    const streams = document.createElement("template")
    streams.innerHTML = await response.text()
    streams.content.querySelector('turbo-stream[target^="note-title-"]')?.remove()
    this.markCurrentRow(streams.content)
    window.Turbo.renderStreamMessage(streams.innerHTML)
  }

  // The server marked the row from the page the save left, which may no
  // longer be the one open.
  markCurrentRow(streams) {
    const link = streams.querySelector("turbo-stream template")?.content.querySelector(".note__link")
    if (!link) return

    const current = link.getAttribute("href") === window.location.pathname
    link.classList.toggle("note__link--current", current)
    if (current) link.setAttribute("aria-current", "page")
    else link.removeAttribute("aria-current")
  }
}

// A field that is gone and whose user signed out since is left alone.
function retryAll() {
  titles.forEach((title) => {
    if (title.listener || title.session === currentSession()) title.retry()
  })
}

window.addEventListener("pagehide", () => titles.forEach((title) => title.flush()))
window.addEventListener("online", retryAll)
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible") retryAll()
})
