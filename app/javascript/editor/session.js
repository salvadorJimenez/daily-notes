// The note page as the server serves it now, to recover from a refused CSRF
// token: "signed-out", "failed", or { note, adoptToken } while it is still this
// user's. `note` is that page's note editor.
export async function freshNotePage(url, signInUrl, userId) {
  const response = await fetch(url, { headers: { "Accept": "text/html" }, cache: "no-store" })
  const signedOut = response.redirected && new URL(response.url).pathname === signInUrl
  // 404: somebody else is signed in now.
  if (signedOut || response.status === 404) return "signed-out"
  if (!response.ok) return "failed"

  const page = new DOMParser().parseFromString(await response.text(), "text/html")
  const token = page.querySelector('meta[name="csrf-token"]')?.content
  const meta = document.querySelector('meta[name="csrf-token"]')
  const note = page.querySelector(`[data-editor-user-id-value="${userId}"]`)
  if (!token || !meta || !note) return "failed"

  return { note, adoptToken: () => { meta.content = token } }
}
