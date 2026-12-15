# frozen_string_literal: true

require 'rails_helper'

# V4/S4 (odd/tasks/visual-improvements.md): the app sidebar gets a drag handle
# on its right edge — dragging (real trusted Selenium pointer input, NOT
# synthetic JS events) resizes it between a minimum (today's 260px, clamped
# down on narrow viewports so it never exceeds the maximum) and a maximum of
# 25% of the viewport width; it is also keyboard accessible (role="separator"
# with ArrowLeft/ArrowRight steps, Home/End jumps), double-click resets to the
# default width, and the chosen width is remembered in localStorage across
# full reloads AND Turbo navigations (a Turbo visit swaps the whole body, so
# the width must be re-applied on every render). All width assertions are
# numeric (getBoundingClientRect vs window.innerWidth) with deadline loops
# that RAISE on timeout instead of silently passing.
RSpec.describe 'Sidebar resize handle', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder) { create(:folder, user: user, name: 'Alfa') }
  let!(:note) { create(:note, folder: folder, title: 'Alfa nota 0') }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  # 1200x800: maximum = 25% of 1200 = 300px, minimum = min(260, 300) = 260px.
  def use_viewport(width, height)
    page.driver.browser.manage.window.resize_to(width, height)
  end

  # Deadline wait that RAISES on timeout (never a swallowed Timeout): the
  # check runs BETWEEN Selenium calls — Timeout.timeout would interrupt an
  # in-flight driver HTTP request mid-call and corrupt the whole session.
  def wait_for!(what, timeout: 5)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    loop do
      value = yield
      return value if value
      raise "Timed out after #{timeout}s waiting for #{what}" if deadline_passed?(deadline)

      sleep 0.02
    end
  end

  def sidebar_width
    page.evaluate_script("document.querySelector('.sidebar').getBoundingClientRect().width")
  end

  def viewport_max
    page.evaluate_script('window.innerWidth * 0.25')
  end

  # Real trusted pointer drag via the W3C Actions API (the same trusted input
  # path a human uses — synthetic JS PointerEvents would only test our own
  # listeners against themselves). Several `move_by` steps produce a sequence
  # of trusted `pointermove` events between the down and the up, like a real
  # cursor drag. The final position is clamped inside the viewport — Chrome's
  # Actions API rejects moves out of bounds (a human cursor physically can't
  # leave the screen either).
  def drag_handle_by(delta_x, steps: 8)
    start_x, start_y, target_x = drag_coordinates(delta_x)
    builder = page.driver.browser.action.move_to_location(start_x, start_y).pointer_down(:left)

    drag_steps((target_x - start_x).round, steps).each { |dx| builder.move_by(dx, 0) }
    builder.pointer_up(:left).perform
  end

  # The drag path clamped inside the viewport — Chrome's Actions API rejects
  # moves out of bounds (a human cursor physically can't leave the screen).
  def drag_coordinates(delta_x)
    rect = find('.sidebar-resize-handle').native.rect
    start_x = rect['x'] + (rect['width'] / 2)
    start_y = rect['y'] + (rect['height'] / 2)
    target_x = (start_x + delta_x).clamp(2, page.evaluate_script('window.innerWidth') - 2)
    [start_x, start_y, target_x]
  end

  # Integer steps that sum EXACTLY to `total` (naive rounded steps can
  # overshoot the clamped in-bounds target on the last move).
  def drag_steps(total, steps)
    (1..steps).map { |i| (total * i / steps) - (total * (i - 1) / steps) }
  end

  def sidebar_aria(attr)
    find('.sidebar-resize-handle')["aria-#{attr}"]
  end

  describe 'pointer drag' do
    it 'widens the sidebar and clamps it at 25% of the viewport width' do
      use_viewport(1200, 800)
      visit root_path

      drag_handle_by(2_000)
      wait_for!('the sidebar to clamp at the 25% maximum') do
        sidebar_width.between?(viewport_max - 1, viewport_max + 1)
      end

      # The NEXT interaction after the drag still works: a note link click
      # (the folder renders collapsed, so expand it first).
      find('.folder__header', text: 'Alfa').click
      find('.note__link', text: 'Alfa nota 0', exact_text: true).click
      expect(page).to have_selector('.note-editor__title', text: 'Alfa nota 0')
      wait_for!('the sidebar to keep its width after the Turbo navigation') do
        sidebar_width.between?(viewport_max - 1, viewport_max + 1)
      end
    end

    it 'narrows the sidebar and clamps it at the minimum width' do
      use_viewport(1200, 800)
      visit root_path

      # Widen first so a left drag has room to shrink.
      drag_handle_by(2_000)
      wait_for!('the sidebar to clamp at the maximum') { sidebar_width >= viewport_max - 1 }

      drag_handle_by(-2_000)
      wait_for!('the sidebar to clamp at the 260px minimum') do
        (sidebar_width - 260).abs <= 1
      end
    end
  end

  describe 'keyboard resize' do
    it 'steps with ArrowLeft/ArrowRight and jumps with Home/End, keeping aria-valuenow in sync' do
      use_viewport(1200, 800)
      visit root_path

      handle = find('.sidebar-resize-handle')
      expect(handle['role']).to eq('separator')
      expect(handle['aria-orientation']).to eq('vertical')
      expect(handle['tabindex']).to eq('0')

      handle.send_keys(:end)
      wait_for!('End to jump to the maximum') { sidebar_width >= viewport_max - 1 }

      handle.send_keys(:arrow_left)
      wait_for!('ArrowLeft to step down') { (sidebar_width - (viewport_max - 32)).abs <= 1 }
      expect(sidebar_aria('valuenow').to_f).to be_within(1).of(sidebar_width)

      handle.send_keys(:home)
      wait_for!('Home to jump to the minimum') { (sidebar_width - 260).abs <= 1 }
      expect(sidebar_aria('valuenow').to_f).to be_within(1).of(sidebar_width)
      expect(sidebar_aria('valuemin').to_f).to be_within(1).of(260)
      expect(sidebar_aria('valuemax').to_f).to be_within(1).of(viewport_max)
    end

    it 'resets to the default width on double-click' do
      use_viewport(1200, 800)
      visit root_path

      handle = find('.sidebar-resize-handle')
      handle.send_keys(:end)
      wait_for!('End to jump to the maximum') { sidebar_width >= viewport_max - 1 }

      handle.double_click
      wait_for!('double-click to reset to the 260px default') do
        (sidebar_width - 260).abs <= 1
      end
    end
  end

  describe 'width memory' do
    it 'remembers the width across a full page reload' do
      use_viewport(1600, 800)
      visit root_path

      # 25% of 1600 = 400px.
      drag_handle_by(2_000)
      wait_for!('the sidebar to clamp at the 400px maximum') do
        (sidebar_width - 400).abs <= 1
      end

      visit root_path
      wait_for!('the width to survive the reload') { (sidebar_width - 400).abs <= 1 }
    end

    it 'remembers the width across Turbo navigations' do
      use_viewport(1600, 800)
      visit root_path

      drag_handle_by(2_000)
      wait_for!('the sidebar to clamp at the 400px maximum') do
        (sidebar_width - 400).abs <= 1
      end

      # A Turbo Drive visit swaps the whole body (the sidebar is re-rendered
      # from scratch) — the width must be re-applied, not reset.
      find('.folder__header', text: 'Alfa').click
      find('.note__link', text: 'Alfa nota 0', exact_text: true).click
      expect(page).to have_selector('.note-editor__title', text: 'Alfa nota 0')
      wait_for!('the width to survive the Turbo navigation') { (sidebar_width - 400).abs <= 1 }
    end

    it 'shrinks automatically when the browser window gets narrower' do
      use_viewport(1600, 800)
      visit root_path

      drag_handle_by(2_000)
      wait_for!('the sidebar to clamp at the 400px maximum') do
        (sidebar_width - 400).abs <= 1
      end

      # The live resize must clamp immediately (no reload needed) and never
      # exceed 25% of the CURRENT viewport.
      use_viewport(800, 700)
      wait_for!('the live resize to clamp at 25% of the new viewport') do
        sidebar_width <= viewport_max + 0.5
      end

      # A full reload after the shrink must also come back clamped.
      visit root_path
      wait_for!('the reloaded page to clamp at 25% of the viewport') do
        sidebar_width <= viewport_max + 0.5
      end
    end

    it 'never lets the minimum exceed the maximum on a very narrow viewport' do
      # 25% of 400 = 100px < today's 260px minimum: the minimum shrinks to
      # whatever fits, so min == max and the width is exactly 25%.
      use_viewport(400, 700)
      visit root_path

      wait_for!('the sidebar to sit at exactly 25% of the narrow viewport') do
        (sidebar_width - viewport_max).abs <= 1
      end
    end
  end

  describe 'layout integrity' do
    it 'fills the viewport with sidebar + handle + main panel, no gap or overlap' do
      use_viewport(1200, 800)
      visit root_path

      drag_handle_by(2_000)
      wait_for!('the sidebar to clamp at the maximum') { sidebar_width >= viewport_max - 1 }

      geometry = page.evaluate_script(<<~JS)
        (() => {
          const rect = (s) => document.querySelector(s).getBoundingClientRect();
          const sidebar = rect('.sidebar');
          const handle = rect('.sidebar-resize-handle');
          const main = rect('.main-panel');
          return {
            total: sidebar.width + handle.width + main.width,
            innerWidth: window.innerWidth,
            gap: handle.left - sidebar.right,
            mainGap: main.left - handle.right
          };
        })()
      JS

      expect(geometry['total']).to be_within(1).of(geometry['innerWidth'])
      expect(geometry['gap'].abs).to be <= 1
      expect(geometry['mainGap'].abs).to be <= 1
    end

    it 'keeps the 720px note editor intact when the sidebar is at its maximum' do
      use_viewport(1600, 800)
      visit note_path(note)

      drag_handle_by(2_000)
      wait_for!('the sidebar to clamp at the maximum') { sidebar_width >= viewport_max - 1 }

      editor_width = page.evaluate_script(
        "document.querySelector('.note-editor').getBoundingClientRect().width"
      )
      expect(editor_width).to be <= 720.5
    end
  end

  describe 'previous behavior (preservation)' do
    it 'still collapses and re-expands the TABLEROS section after resizing' do
      use_viewport(1200, 800)
      visit root_path

      handle = find('.sidebar-resize-handle')
      handle.send_keys(:end)
      wait_for!('End to jump to the maximum') { sidebar_width >= viewport_max - 1 }

      find('.sidebar-section.tableros .sidebar-section__header').click
      expect(page).to have_selector('.sidebar-section.tableros.collapsed')

      find('.sidebar-section.tableros .sidebar-section__header').click
      expect(page).to have_no_selector('.sidebar-section.tableros.collapsed')
    end
  end
end
