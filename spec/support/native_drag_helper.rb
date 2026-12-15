# frozen_string_literal: true

# Drives `sortable_controller.js`'s native-HTML5-drag code path
# (`forceFallback: false`, see the controller's own header comment) end to
# end in headless Chrome/Selenium via SYNTHETIC (JS-dispatched, non-trusted)
# `PointerEvent`/`DragEvent`s, instead of Capybara's W3C Actions API.
#
# Why not the Actions API: a real native HTML5 drag can only be INITIATED by
# the browser's own OS-level drag session once it recognizes a genuine drag
# gesture (`element.draggable = true` + a real pointer-down-and-move). Even
# TRUSTED synthetic input dispatched through Selenium's Actions API/CDP
# `Input.dispatchMouseEvent` does not reliably trigger that OS-level
# recognition in headless Chrome (verified empirically: driving
# `forceFallback: false` with the Actions API produced zero DOM movement —
# no native `dragstart` ever fired). Chrome DevTools Protocol has a
# dedicated `Input.dispatchDragEvent`/`Input.setInterceptDrags` pair for
# exactly this gap, but it requires standing up CDP event-stream plumbing
# Selenium/Capybara don't expose out of the box.
#
# Why synthetic events work instead: SortableJS's own event listeners never
# check `event.isTrusted` anywhere in its source (grepped the vendored
# `vendor/javascript/sortablejs.js` — zero matches) — they're plain
# `addEventListener` handlers that respond to ANY dispatched event
# regardless of trust. This SortableJS build (1.15.7) prefers Pointer
# Events over Mouse Events when `PointerEvent` is available (true in
# headless Chrome) — `_onTapStart` is bound to `pointerdown`, not
# `mousedown`, so the sequence below must start there, not with a
# `MouseEvent`. Verified step by step: a synthetic `pointerdown` correctly
# flips `element.draggable` to `true` and attaches SortableJS's own native
# `dragstart` listener; a synthetic `DragEvent('dragstart', ...)` on the
# source then correctly triggers SortableJS's setup (ghost/clone, active
# state); `dragenter`+`dragover` on the target compute the reorder
# insertion exactly like a real cursor move would; `drop` fires the real
# `onEnd` callback (mirrors the vendored `_onDrop` implementation noted in
# `sortable_controller.js`'s own comments).
#
# A SAME-list reorder settles after a single `dragover`. A CROSS-list move
# does not: verified directly (instrumented `.sortable-chosen`'s live
# parent list) that one `dragenter` + one `dragover` leaves the dragged
# row in its ORIGINAL list — SortableJS's cross-list swap logic needs
# several `dragover` readings at the same target before it completes the
# transfer (mirrors how a real cursor continuously reports `dragover`
# while hovering, which a single synthetic event does not replicate). A
# small burst of `dragover` events fixes this for both same-list and
# cross-list drags alike (extra same-list `dragover` calls are idempotent
# once the insertion has already settled).
#
# This is the mechanism that resolved the nested-Sortable regression this
# PR introduced (`board_view_reorder_spec.rb`'s column drag never fired
# `end` when a task-level Sortable was mounted nested inside each column
# under `forceFallback: true`): that bug lives entirely in SortableJS's
# `forceFallback` fallback code path (its floating "ghost" clone + shared
# `_emulateDragOver` polling interacting badly across nested instances) —
# native HTML5 drag mode does not share that code path at all, and does
# not reproduce the bug (confirmed via direct instrumentation: no stray
# `sortable-fallback` clone is ever created in native mode, and `end`
# fires reliably on the correct source instance every time).
#
# `dragover` and `drop` are dispatched inside the SAME synchronous
# `execute_script` call, not two separate Ruby-level round-trips. Verified
# directly (via instrumented `addEventListener`/`removeEventListener`
# logging) that SortableJS's own document-level `drop` listener sometimes
# gets torn down by an unrelated cleanup pass in the gap between two
# separate CDP round-trips (this app mounts several Stimulus controllers —
# `inline-edit`, `context-menu` — on the SAME elements SortableJS
# physically moves during a live `dragover` reorder, and the resulting
# DOM-mutation churn can race with SortableJS's own listener bookkeeping).
# Keeping `dragover` and `drop` in one synchronous script closes that gap
# entirely — nothing else gets a turn on the event loop in between.
module NativeDragHelper
  # `sortable_controller.js#persist` fires an ASYNC `fetch` from `onEnd`
  # (awaited internally, but not by anything in the DOM the test can
  # observe). Firing the synthetic drag sequence below is much faster than
  # a real Actions-API gesture (each step is a single CDP round-trip, not a
  # multi-hundred-millisecond scripted pointer path) — fast enough that a
  # fixed trailing `sleep` is not reliably longer than the in-flight fetch,
  # so a test's own subsequent `visit` can navigate away and abort the
  # PATCH before the server ever receives it (observed directly: the
  # optimistic DOM move landed correctly, but a reload right afterwards
  # showed the ORIGINAL pre-drag order, meaning the request never
  # persisted). `wait_for_fetch_settle` tracks real `window.fetch` calls
  # via a tiny instrumented wrapper and blocks until one that started
  # AFTER this `native_drag` call began has fully resolved, instead of
  # guessing at a "long enough" sleep.
  # `wait_for_persist: false` skips the trailing wait for the fetch to
  # settle — needed by specs that deliberately fire a SECOND drag while a
  # FIRST request is still in flight (e.g. an in-flight-guard regression
  # test): waiting here would let the first request's slow response land
  # before the second drag starts, defeating the very race the test wants
  # to exercise.
  def native_drag(source, target, wait_for_persist: true)
    install_fetch_tracker
    fetches_before = page.evaluate_script('window.__fetchTracker.started')

    dispatch_pointerdown(source)
    sleep 0.05
    dispatch_dragstart(source)
    sleep 0.1
    dispatch_dragover_and_drop(target)

    wait_for_fetch_settle(fetches_before) if wait_for_persist
  end

  private

  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  # instrumentation; splitting the wrapper further would obscure the
  # single `window.fetch` override it installs.
  def install_fetch_tracker
    page.execute_script(<<~JS)
      if (!window.__fetchTracker) {
        window.__fetchTracker = { started: 0, pending: 0, urls: [] };
        const originalFetch = window.fetch;
        window.fetch = function (...args) {
          window.__fetchTracker.started += 1;
          window.__fetchTracker.pending += 1;
          window.__fetchTracker.urls.push(String(args[0]));
          return originalFetch.apply(this, args).finally(() => {
            window.__fetchTracker.pending -= 1;
          });
        };
      }
    JS
  end
  # rubocop:enable Metrics/MethodLength

  # Not every drag necessarily fires a request (e.g. a genuine no-op drop);
  # the timeout is a ceiling, not an expected wait — real assertions in the
  # calling spec surface a stalled/failed request as their own failure
  # instead of this helper hanging indefinitely. The deadline is checked
  # BETWEEN Selenium calls (never with Timeout.timeout: firing it mid-call
  # interrupts an in-flight driver HTTP request and corrupts the whole
  # session for the rest of the run).
  def wait_for_fetch_settle(fetches_before, timeout: 5)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    loop do
      state = page.evaluate_script('window.__fetchTracker')
      return if state['started'] > fetches_before && state['pending'].zero?
      return if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.02
    end
  end

  def dispatch_pointerdown(source)
    page.execute_script(<<~JS, source)
      const [source] = arguments;
      window.__nativeDragDataTransfer = new DataTransfer();
      const sr = source.getBoundingClientRect();
      source.dispatchEvent(new PointerEvent('pointerdown', {
        bubbles: true, cancelable: true, button: 0, pointerId: 1, isPrimary: true,
        clientX: sr.x + sr.width / 2, clientY: sr.y + sr.height / 2
      }));
    JS
  end

  def dispatch_dragstart(source)
    page.execute_script(<<~JS, source)
      const [source] = arguments;
      const sr = source.getBoundingClientRect();
      source.dispatchEvent(new DragEvent('dragstart', {
        bubbles: true, cancelable: true,
        clientX: sr.x + sr.width / 2, clientY: sr.y + sr.height / 2,
        dataTransfer: window.__nativeDragDataTransfer
      }));
    JS
  end

  # `dragenter` + a small `dragover` burst compute the reorder insertion
  # (mirrors a real cursor hovering); `drop` fires immediately afterwards
  # IN THE SAME SCRIPT — see the file header comment for why both of these
  # matter (cross-list settling, and closing the round-trip gap where an
  # unrelated cleanup can tear down SortableJS's own `drop` listener).
  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  # drag simulation; splitting it further would obscure the single
  # dragenter -> dragover-burst -> drop sequence.
  def dispatch_dragover_and_drop(target, dragover_repeats: 6)
    page.execute_script(<<~JS, target)
      const [target] = arguments;
      const tr = target.getBoundingClientRect();
      const cx = tr.x + tr.width / 2;
      const cy = tr.y + tr.height / 2;
      target.dispatchEvent(new DragEvent('dragenter', {
        bubbles: true, cancelable: true, clientX: cx, clientY: cy,
        dataTransfer: window.__nativeDragDataTransfer
      }));
      for (let i = 0; i < #{dragover_repeats}; i++) {
        target.dispatchEvent(new DragEvent('dragover', {
          bubbles: true, cancelable: true, clientX: cx, clientY: cy + i,
          dataTransfer: window.__nativeDragDataTransfer
        }));
      }
      target.dispatchEvent(new DragEvent('drop', {
        bubbles: true, cancelable: true, clientX: cx, clientY: cy,
        dataTransfer: window.__nativeDragDataTransfer
      }));
    JS
  end
  # rubocop:enable Metrics/MethodLength
end

RSpec.configure do |config|
  config.include NativeDragHelper, type: :system
end
