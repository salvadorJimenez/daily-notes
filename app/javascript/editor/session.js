// The page at `url` as the server serves it now, to recover from a refused CSRF
// token: "signed-out", "failed", or { page, adoptToken }.
export async function freshPage(url, signInUrl) {
  const response = await fetch(url, { headers: { "Accept": "text/html" }, cache: "no-store" })
  const signedOut = response.redirected && new URL(response.url).pathname === signInUrl
  // 404: somebody else is signed in now.
  if (signedOut || response.status === 404) return "signed-out"
  if (!response.ok) return "failed"

  const page = new DOMParser().parseFromString(await response.text(), "text/html")
  const token = page.querySelector('meta[name="csrf-token"]')?.content
  const meta = document.querySelector('meta[name="csrf-token"]')
  if (!token || !meta) return "failed"

  return { page, adoptToken: () => { meta.content = token } }
}

// The note page, while it is still this user's: `note` is its note editor.
export async function freshNotePage(url, signInUrl, userId) {
  const fresh = await freshPage(url, signInUrl)
  if (typeof fresh === "string") return fresh

  const note = fresh.page.querySelector(`[data-editor-user-id-value="${userId}"]`)
  return note ? { note, adoptToken: fresh.adoptToken } : "failed"
}
