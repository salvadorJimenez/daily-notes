# frozen_string_literal: true

require 'rails_helper'

# T11/S14 (odd/tasks/notes-sidebar-improvements.md): ".sidebar-section" is the
# scroll container (overflow-y: auto), so its header button, the NOTAS sort
# control and the "+" button scrolled away with the content and the user
# "ya no podia ordenar las notas". The new `.sidebar-section__bar` (header +
# sort + add, flex row) is `position: sticky; top: 0` INSIDE the section, so
# it stays pinned at the top of the section's visible area while the list
# slides under it. Real browser driver required: sticky positioning, anchor
# positioning and getBoundingClientRect geometry only exist in a rendered page.
RSpec.describe 'Sidebar sticky section bars', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:folder_a) { create(:folder, user: user, name: 'Alfa') }
  let!(:folder_b) { create(:folder, user: user, name: 'Beta') }

  # 2 folders x 15 notes + 20 boards: both sections overflow their 50/50 slot
  # at the fixed 1200x700 viewport, so the lists really scroll.
  before do
    15.times do |n|
      create(:note, folder: folder_a, title: "Alfa nota #{n}")
      create(:note, folder: folder_b, title: "Beta nota #{n}")
    end
    20.times { |n| create(:board, user: user, name: "Tablero #{n}") }

    driven_by(:selenium_chrome_headless)
    login_as(user, password)
    page.driver.browser.manage.window.resize_to(1200, 700)

    expand_folder('Alfa')
    expand_folder('Beta')
  end

  # The sidebar remembers expanded folders across reloads (T9) and the server
  # renders them collapsed; expand atomically in the browser so no Turbo swap
  # can leave a stale element between find and click.
  def expand_folder(name)
    page.execute_script(
      "const folder = [...document.querySelectorAll('.sidebar-section.notas li.folder')]" \
      ".find((el) => { const n = el.querySelector(':scope > .folder__row .folder__name');" \
      "return n && n.textContent.trim() === #{name.to_json}; });" \
      "if (folder && folder.classList.contains('collapsed')) " \
      "folder.querySelector(':scope > .folder__row .folder__header').click()"
    )
  end

  def scroll_section_to_bottom(name)
    page.execute_script(
      "const s = document.querySelector('.sidebar-section.#{name}'); s.scrollTop = s.scrollHeight"
    )
  end

  # Vertical distance between the bar's top and its section's top — 0 while
  # the bar is pinned at the top of the section's visible area.
  def bar_offset(name)
    page.evaluate_script(<<~JS)
      (() => {
        const section = document.querySelector('.sidebar-section.#{name}');
        const bar = section && section.querySelector('.sidebar-section__bar');
        if (!bar) return null;
        return bar.getBoundingClientRect().top - section.getBoundingClientRect().top;
      })()
    JS
  end

  def height_of(selector)
    page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().height")
  end

  def focused?(selector)
    page.evaluate_script(
      "document.activeElement === document.querySelector(#{selector.to_json})"
    )
  end

  it 'keeps the NOTAS bar pinned with a working sort menu and "+" after scrolling' do
    scroll_section_to_bottom('notas')

    expect(bar_offset('notas')).to be_within(1).of(0)

    # Sort: the trigger lives in the pinned bar, the panel opens fully visible
    # (never clipped by the viewport, never covered by the bar itself) and an
    # option is actually clickable while the list is scrolled down.
    find('.sidebar-section.notas .sidebar-section__sort .context-menu__trigger').click
    expect(page).to have_selector('.sidebar-section.notas .context-menu__panel', visible: true)

    geometry = page.evaluate_script(<<~JS)
      (() => {
        const section = document.querySelector('.sidebar-section.notas');
        const bar = section.querySelector('.sidebar-section__bar');
        const panel = section.querySelector('.context-menu__panel');
        if (!bar || !panel) return null;
        const p = panel.getBoundingClientRect();
        const b = bar.getBoundingClientRect();
        return {
          clipped: p.top < 0 || p.bottom > window.innerHeight ||
                   p.left < 0 || p.right > window.innerWidth,
          underBar: p.top < b.bottom - 1
        };
      })()
    JS
    expect(geometry['clipped']).to be(false)
    expect(geometry['underBar']).to be(false)

    click_button 'Nombre (A-Z)'
    # The PATCH is an async Turbo submit — wait for the redirect re-render
    # (the saved option becomes the marker, menu closed/hidden) before
    # checking the persisted value (same pattern as notes_sort_spec).
    expect(page).to have_selector('.context-menu__option[aria-current="true"]',
                                  text: 'Nombre (A-Z)', visible: :hidden)
    expect(user.reload.notes_sort).to eq('name_asc')

    # "+": activates the inline create row even when the list is scrolled down.
    find('.sidebar-section.notas .sidebar-section__add').click
    expect(page).to have_selector('.folder--inline-form .inline-form__input')
    expect(focused?('.folder--inline-form .inline-form__input')).to be(true)
  end

  it 'keeps the TABLEROS bar pinned with a working "+" after scrolling' do
    scroll_section_to_bottom('tableros')

    expect(bar_offset('tableros')).to be_within(1).of(0)

    find('.sidebar-section.tableros .sidebar-section__add').click
    expect(page).to have_selector('.board--inline-form .inline-form__input')
    expect(focused?('.board--inline-form .inline-form__input')).to be(true)
  end

  it 'shrinks a collapsed section to its bar only (the bar replaces the header row)' do
    find('.sidebar-section.notas .sidebar-section__header').click
    expect(page).to have_selector('.sidebar-section.notas.collapsed')

    expect(height_of('.sidebar-section.notas')).to be_within(1)
      .of(height_of('.sidebar-section.notas .sidebar-section__bar'))
  end

  it 'slides the list content under the opaque bar when scrolled' do
    scroll_section_to_bottom('notas')

    # A note row must currently span the bar's band (content really scrolled
    # up there), and at a point where row and bar overlap the TOPMOST element
    # must be the bar (or inside it) — content paints UNDER the bar, not over it.
    result = page.evaluate_script(<<~JS)
      (() => {
        const section = document.querySelector('.sidebar-section.notas');
        const bar = section.querySelector('.sidebar-section__bar');
        if (!bar) return { anyUnder: false, hitInBar: false };
        const b = bar.getBoundingClientRect();
        const rows = [...section.querySelectorAll('.note__link')]
          .map((r) => r.getBoundingClientRect())
          .filter((r) => r.height > 0 && r.top < b.bottom && r.bottom > b.top);
        if (rows.length === 0) return { anyUnder: false, hitInBar: false };
        const r = rows[0];
        const x = Math.min(Math.max(r.left + 20, b.left + 8), b.right - 60);
        const y = (Math.max(r.top, b.top) + Math.min(r.bottom, b.bottom)) / 2;
        const hit = document.elementFromPoint(x, y);
        return { anyUnder: true, hitInBar: !!(hit && bar.contains(hit)) };
      })()
    JS

    expect(result['anyUnder']).to be(true)
    expect(result['hitInBar']).to be(true)
  end
end
