import { Controller } from "@hotwired/stimulus"
import { forgetUnsaved, notifyFailure, renewStaleSession } from "failed_responses"

// visual-improvements V3 (S3, decision L8): the live-apply half of the note
// settings. Each radio group in shared/_settings_dialog carries
// `data-settings-attribute` (the <html> attribute to flip, e.g.
// "data-note-font") and `data-settings-preference` (the /preference column
// name, e.g. "note_font"); on a radio `change` this controller sets the
// attribute on document.documentElement IMMEDIATELY (so the open note
// editor restyles without any round trip) and then PATCHes the preference
// server-side so the server renders the same attributes on the next
// request (reload / Turbo navigation, see the layout's <html> tag).
//
// Storage is one discrete-step column on `users` per preference (like
// notes_sort); an invalid value is never persisted server-side (inclusion
// validation), and the JSON endpoint answers 204/422 — no redirect, no page
// change.
//
// <html> outlives Turbo visits, so connect() re-checks the groups' radios from
// it: a cached page (browser Back) never shows an older choice.
//
// boards-redesign B7 (S7): the board view switcher
// (boards/_view_switcher.html.erb) reuses this with
// `data-settings-scope`, a selector for the ancestor that takes the attribute
// instead of <html>.
//
// odd/tasks/data-loss-audit.md G2: one save per preference at a time and only
// the latest choice waits behind it, so the server gets them in order. When
// the latest cannot be saved, the screen goes back to the stored value and a
// notice (failed_responses.js, `data-settings-failure`) says so.

// Preference → { stored, latest } while it is being saved. It outlives the
// control that started the save.
const saving = new Map()

const SIGNED_OUT = "Tu sesión terminó: "

const groupsOf = (preference) => document.querySelectorAll(`[data-settings-preference="${preference}"]`)

// The element that takes the group's attribute.
function targetOf(group) {
  const scope = group.getAttribute("data-settings-scope")
  return scope ? group.closest(scope) : document.documentElement
}

const valueOf = (group) => targetOf(group).getAttribute(group.getAttribute("data-settings-attribute"))

function check(group, value) {
  group.querySelectorAll("input[type=radio]").forEach((radio) => { radio.checked = radio.value === value })
}

// Puts `value` on screen wherever the preference shows.
function show(preference, value) {
  for (const group of groupsOf(preference)) {
    // An attribute inside <body> is part of Turbo's page snapshots: older ones
    // would bring another choice back on browser Back.
    if (group.hasAttribute("data-settings-scope") && valueOf(group) !== value) window.Turbo?.cache.clear()
    targetOf(group).setAttribute(group.getAttribute("data-settings-attribute"), value)
    check(group, value)
  }
}

async function send(url, preference, value) {
  try {
    await renewStaleSession()
    // The csrf-token meta tag only exists when forgery protection is on
    // (production/development); test renders pages without it, and a missing
    // token must never stop the request.
    const token = document.querySelector('meta[name="csrf-token"]')

    return await fetch(url, {
      method: "PATCH",
      headers: {
        "Accept": "application/json",
        "Content-Type": "application/json",
        ...(token ? { "X-CSRF-Token": token.content } : {})
      },
      body: JSON.stringify({ preference: { [preference]: value } }),
      keepalive: true
    })
  } catch {
    return null
  }
}

async function save(url, preference, state, failure) {
  saving.set(preference, state)
  let value, response, saved
  do {
    value = state.latest
    response = await send(url, preference, value)
    saved = Boolean(response?.ok && !response.redirected)
    if (saved) state.stored = value
  } while (state.latest !== value)
  saving.delete(preference)

  // A page rendered while the save was under way can show an older choice.
  show(preference, state.stored)
  if (!saved) notifyFailure(`preference-${preference}`, response, failure, SIGNED_OUT)
}

export default class extends Controller {
  static values = { url: String }

  connect() {
    const selector = "[data-settings-preference]"
    const groups = this.element.matches(selector) ? [this.element] : this.element.querySelectorAll(selector)
    for (const group of groups) {
      const preference = group.getAttribute("data-settings-preference")
      const pending = saving.get(preference)
      if (pending) show(preference, pending.latest)
      else check(group, valueOf(group))
    }
  }

  changePreference(event) {
    const input = event.target
    if (input.type !== "radio") return

    const group = input.closest("[data-settings-preference]")
    if (!group) return

    const preference = group.getAttribute("data-settings-preference")
    const pending = saving.get(preference)
    // With nothing under way, what is on screen is what is stored.
    const stored = valueOf(group)

    show(preference, input.value)
    forgetUnsaved(`preference-${preference}`)
    if (pending) pending.latest = input.value
    else save(this.urlValue, preference, { stored, latest: input.value }, group.getAttribute("data-settings-failure"))
  }
}
