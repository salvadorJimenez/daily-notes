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
#
# boards-redesign B8/S12 added the real-pointer-path variants below
# (`native_drag_along_path` and its dispatch half). They share this module
# (the fetch tracker, the drag-start state and the settle waits are common)
# and the embedded JS heredocs inflate the line count, so the module length
# limit is disabled here rather than splitting one drag-simulation surface
# across two files.
# rubocop:disable Metrics/ModuleLength -- single cohesive drag-simulation
# module; see the comment above.
module NativeDragHelper
  # Steps the pointer sweep samples between the drag start point and the
  # drop point (boards-redesign B8/S12). A real cursor reports `dragover`
  # continuously; each sample below dispatches `dragenter` + `dragover` on
  # the element actually under it, so nested lists along the way see the
  # same event stream a real browser drag produces.
  DRAG_PATH_STEPS = 24

  # Real pause between sweep samples: lets SortableJS's own timers run
  # between dragovers the way a real drag's frame cadence does (see
  # `dispatch_dragover_path_and_drop`).
  DRAG_PATH_STEP_PAUSE = 0.05

  # `sortable_controller.js#persist` fires an ASYNC `fetch` from `onEnd`
  # (awaited internally, but not by anything in the DOM the test can
  # observe). Firing the synthetic drag sequence below is much faster than
  # a real Actions-API gesture, so a fixed trailing `sleep` is not reliably
  # longer than the in-flight fetch: a test's own subsequent `visit` can
  # navigate away and abort the PATCH before the server receives it
  # (observed directly: the optimistic DOM move landed, but a reload showed
  # the ORIGINAL order — the request never persisted).
  # `wait_for_fetch_settle` tracks real `window.fetch` calls via a tiny
  # instrumented wrapper and blocks until one that started AFTER this
  # `native_drag` call began has fully resolved, instead of guessing at a
  # "long enough" sleep. `wait_for_persist: false` skips that wait — needed
  # by specs that deliberately fire a SECOND drag while a FIRST request is
  # still in flight (an in-flight-guard regression test): waiting would let
  # the first response land before the second drag starts, defeating the
  # race the test wants to exercise.
  def native_drag(source, target, wait_for_persist: true)
    begin_native_drag(source)
    complete_native_drag(target, wait_for_persist: wait_for_persist)
  end

  # Phase-based variant of `native_drag` for specs that must observe the
  # board's UI BETWEEN the drag start and the drop (boards-redesign B2: the
  # drop placeholder, the lifted drag preview —
  # spec/system/board_view_task_drag_spec.rb): `begin_native_drag` performs
  # the pointerdown + dragstart half, `complete_native_drag` the
  # dragenter/dragover-burst + drop + dragend half, mirroring `native_drag`'s
  # trailing waits (animation settle + fetch settle).
  def begin_native_drag(source)
    install_fetch_tracker
    @native_drag_fetches_before = page.evaluate_script('window.__fetchTracker.started')
    @native_drag_source = source
    @native_drag_source_point = element_point(source)

    dispatch_pointerdown(source)
    sleep 0.05
    dispatch_dragstart(source)
    sleep 0.1
  end

  def complete_native_drag(target, wait_for_persist: true)
    dispatch_dragover_and_drop(target)

    # `animation: 150` (boards-redesign B2) leaves an `animated` timer on
    # every reflowed item; SortableJS's `_onTapStart` ignores a tap on an
    # item while `animated` is truthy, so a follow-up drag on the SAME item
    # must wait for that timer (same settle discipline as the fetch wait).
    wait_for_animation_settle
    wait_for_fetch_settle(@native_drag_fetches_before) if wait_for_persist
  end

  # Real-cursor-path variant of `native_drag`: instead of dispatching the
  # drag events straight onto the chosen target element, the pointer is
  # swept from the drag start point to `drop_point` ([x, y] viewport
  # coordinates), dispatching `dragenter` + `dragover` on
  # `document.elementFromPoint` at every sample — exactly what a real
  # browser drag delivers (boards-redesign B8: a column drag passes over
  # other columns' task lists, which are nested Sortable lists of another
  # group, and over empty-column drop areas; the on-target dispatch the
  # older helpers use never lands there, so it cannot reproduce a failure
  # rooted in that nesting). The final `drop` + `dragend` still land at
  # `drop_point`.
  def native_drag_along_path(source, drop_point, wait_for_persist: true)
    begin_native_drag(source)
    complete_native_drag_along_path(drop_point, wait_for_persist: wait_for_persist)
  end

  def complete_native_drag_along_path(drop_point, wait_for_persist: true)
    dispatch_dragover_path_and_drop(@native_drag_source_point, drop_point)

    # Same settle discipline as `complete_native_drag` above.
    wait_for_animation_settle
    wait_for_fetch_settle(@native_drag_fetches_before) if wait_for_persist
  end

  # A point inside `element`'s box, as fractions of its width/height (the
  # defaults give the center). Viewport coordinates, ready for
  # `native_drag_along_path`.
  def element_point(element, width_fraction: 0.5, height_fraction: 0.5)
    page.evaluate_script(<<~JS, element)
      ((el) => {
        const r = el.getBoundingClientRect();
        return [Math.round(r.left + r.width * #{format('%.6f', width_fraction)}),
                Math.round(r.top + r.height * #{format('%.6f', height_fraction)})];
      })(arguments[0])
    JS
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
  # instead of this helper hanging indefinitely. Deadline checks run BETWEEN
  # Selenium calls (never with Timeout.timeout: firing it mid-call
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

  # Waits until no item still carries SortableJS's `animated` marker (the
  # pending reflow-animation timer). Same deadline discipline as above.
  def wait_for_animation_settle(timeout: 2)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    loop do
      settled = page.evaluate_script(
        '[...document.querySelectorAll("[data-id]")].every((el) => !el.animated)'
      )
      return if settled
      return if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.02
    end
  end

  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  # instrumentation; the real-pointer hit test belongs to this one script.
  def dispatch_pointerdown(source)
    page.execute_script(<<~JS, source)
      const [source] = arguments;
      window.__nativeDragDataTransfer = new DataTransfer();
      const sr = source.getBoundingClientRect();
      const x = sr.x + sr.width / 2;
      const y = sr.y + sr.height / 2;
      // The element a REAL pointer would hit at the source's center — e.g. a
      // task card's transparent overlay LINK (boards-redesign B2 whole-card
      // drag), the deepest draggable a real drag session starts from — not
      // the card itself.
      const hit = document.elementFromPoint(x, y) || source;
      hit.dispatchEvent(new PointerEvent('pointerdown', {
        bubbles: true, cancelable: true, button: 0, pointerId: 1, isPrimary: true,
        clientX: x, clientY: y
      }));
    JS
  end
  # rubocop:enable Metrics/MethodLength

  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  # instrumentation; the real-pointer hit test belongs to this one script.
  def dispatch_dragstart(source)
    page.execute_script(<<~JS, source)
      const [source] = arguments;
      const sr = source.getBoundingClientRect();
      const x = sr.x + sr.width / 2;
      const y = sr.y + sr.height / 2;
      // Same real-pointer hit test as `dispatch_pointerdown` — in a real
      // browser the `dragstart` fires on the deepest draggable under the
      // pointer (a native link/image drags from itself) and BUBBLES up to
      // the sortable list.
      const hit = document.elementFromPoint(x, y) || source;
      hit.dispatchEvent(new DragEvent('dragstart', {
        bubbles: true, cancelable: true,
        clientX: x, clientY: y,
        dataTransfer: window.__nativeDragDataTransfer
      }));
    JS
  end
  # rubocop:enable Metrics/MethodLength

  # `dragenter` + a small `dragover` burst compute the reorder insertion
  # (mirrors a real cursor hovering); `drop` fires immediately afterwards and
  # the browser's `dragend` fires on the SOURCE right after the drop — all
  # IN THE SAME SCRIPT — see the file header comment for why this matters
  # (cross-list settling, the round-trip gap where an unrelated cleanup can
  # tear down SortableJS's own `drop` listener, and dragend cleanup
  # listeners — e.g. the lifted drag preview is removed on dragend).
  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  # drag simulation; splitting it further would obscure the single
  # dragenter -> dragover-burst -> drop -> dragend sequence.
  def dispatch_dragover_and_drop(target, dragover_repeats: 6)
    source = @native_drag_source
    page.execute_script(<<~JS, target, source)
      const [target, source] = arguments;
      const dragEvent = (type, x, y) => new DragEvent(type, {
        bubbles: true, cancelable: true, clientX: x, clientY: y,
        dataTransfer: window.__nativeDragDataTransfer
      });
      const tr = target.getBoundingClientRect();
      const cx = tr.x + tr.width / 2;
      const cy = tr.y + tr.height / 2;
      target.dispatchEvent(dragEvent('dragenter', cx, cy));
      for (let i = 0; i < #{dragover_repeats}; i++) {
        target.dispatchEvent(dragEvent('dragover', cx, cy + i));
      }
      target.dispatchEvent(dragEvent('drop', cx, cy));
      if (source) source.dispatchEvent(dragEvent('dragend', cx, cy));
    JS
  end
  # rubocop:enable Metrics/MethodLength

  # The pointer sweep behind `native_drag_along_path`: `dragenter` +
  # `dragover` on `document.elementFromPoint` at every sample from `from`
  # to `to`. Each sample is a SEPARATE round trip with a real pause before
  # the next one, exactly like a real drag: a browser reports `dragover`
  # continuously over time, and between reports SortableJS's timers run —
  # including the 30ms post-swap gate that blocks `_onDragOver` while a
  # reflow animation starts (`jt` / `setTimeout(ae, 30)` in the vendored
  # source). A single synchronous burst would swallow EVERY dragover after
  # the first swap (the gate timer never gets a turn on the event loop),
  # which a real user's drag never does — verified via instrumented
  # `_onDragOver` logging. The final `drop` + `dragend` stay in ONE
  # synchronous script for the same reasons `dispatch_dragover_and_drop`
  # keeps its sequence in one script (cross-list settling, the round-trip
  # gap where an unrelated cleanup can tear down SortableJS's own `drop`
  # listener, and `dragend` cleanup listeners).
  def dispatch_dragover_path_and_drop(from_point, to_point)
    1.upto(DRAG_PATH_STEPS) do |step|
      dispatch_dragover_at_point(*sweep_point(from_point, to_point, step))
      sleep DRAG_PATH_STEP_PAUSE
    end
    dispatch_drop_and_dragend_at_point(to_point)
  end

  # The i-th sample of a linear pointer sweep from `from_point` to
  # `to_point` (both [x, y] viewport coordinates).
  def sweep_point(from_point, to_point, step)
    fraction = step / DRAG_PATH_STEPS.to_f
    [(from_point[0] + ((to_point[0] - from_point[0]) * fraction)).round,
     (from_point[1] + ((to_point[1] - from_point[1]) * fraction)).round]
  end

  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  # drag simulation; splitting it further would obscure the single
  # dragenter + dragover pair.
  def dispatch_dragover_at_point(point_x, point_y)
    page.execute_script(<<~JS, point_x, point_y)
      const [x, y] = arguments;
      const el = document.elementFromPoint(x, y);
      if (!el) return;
      const dragEvent = (type) => new DragEvent(type, {
        bubbles: true, cancelable: true, clientX: x, clientY: y,
        dataTransfer: window.__nativeDragDataTransfer
      });
      el.dispatchEvent(dragEvent('dragenter'));
      el.dispatchEvent(dragEvent('dragover'));
    JS
  end
  # rubocop:enable Metrics/MethodLength

  # rubocop:disable Metrics/MethodLength -- embedded JS heredoc, test-only
  # drag simulation; splitting it further would obscure the single
  # dragover + drop + dragend sequence.
  def dispatch_drop_and_dragend_at_point(to_point)
    source = @native_drag_source
    page.execute_script(<<~JS, to_point, source)
      const [to, source] = arguments;
      const dragEvent = (type, x, y) => new DragEvent(type, {
        bubbles: true, cancelable: true, clientX: x, clientY: y,
        dataTransfer: window.__nativeDragDataTransfer
      });
      const el = document.elementFromPoint(to[0], to[1]);
      (el || document.body).dispatchEvent(dragEvent('dragover', to[0], to[1]));
      (el || document.body).dispatchEvent(dragEvent('drop', to[0], to[1]));
      // `dragend` bubbles to the dragged item's Sortable listener in a real
      // browser too (it fires on the drag source element).
      if (source) source.dispatchEvent(dragEvent('dragend', to[0], to[1]));
    JS
  end
  # rubocop:enable Metrics/MethodLength
  # rubocop:enable Metrics/ModuleLength
end

RSpec.configure do |config|
  config.include NativeDragHelper, type: :system
end
