# frozen_string_literal: true

require 'rails_helper'

# Boards-redesign B3 (spec S1 "esta muy pobre, funciona como un MVP", S7
# cards view = mockup B design/boards-redesign/02-tarjetas-ricas.html). These
# specs pin the CARDS-VIEW LAYOUT/STYLE the redesign changes, asserting
# computed style/geometry in a real browser:
#
# - columns are FLEXIBLE: they share the available board width (about 250px
#   min, 360px max) instead of the old fixed 280px;
# - each column header carries a 3px bottom rule keyed by the column NAME
#   (accent for "In Progress", success for "Done", muted otherwise — the
#   same name-keying rule as the existing Done-card muting);
# - cards are roomier: the name wraps instead of being cut, the description
#   stays clamped to 2 lines, and the card lifts (hover shadow);
# - "+ Agregar columna" lives in the board header, next to the title (its
#   turbo target id and append-into-list behavior are unchanged — covered
#   at the request level in spec/requests/columns_spec.rb and by
#   spec/system/board_view_spec.rb);
# - the columns stack vertically when the BOARD AREA is narrow (about
#   700px of content) — a container query, so the app sidebar's width is
#   naturally accounted for (it is fixed/resizable, not part of the
#   measurement).
#
# Drag/reorder behavior (B2) is deliberately NOT duplicated here — it keeps
# its own specs (board_view_task_drag_spec.rb, board_view_task_reorder_spec.rb,
# board_view_reorder_spec.rb), which double as the preserve-guard for this
# change since the same markup/CSS they drive is what B3 restyles.
RSpec.describe 'Board View cards redesign (B3 mockup B layout)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }
  let!(:board) { create(:board, user: user, name: 'Sprint 12') } # seeds To Do/In Progress/Done
  let!(:todo) { board.columns.find_by(name: 'To Do') }
  let!(:task_a) { create(:task, column: todo, name: 'A', description: 'Primera') }

  before do
    driven_by(:selenium_chrome_headless)
    page.driver.browser.manage.window.resize_to(1400, 900)
    login_as(user, password)
  end

  # Selenium's `native.style` cannot take a property array in this version
  # (URI-encoded request); computed styles go through getComputedStyle.
  def computed_style(element, props)
    page.evaluate_script(<<~JS, element, props)
      (function(element, props) {
        const s = getComputedStyle(element);
        return Object.fromEntries(props.map((p) => [p, s[p]]));
      })(arguments[0], arguments[1])
    JS
  end

  # A --color-* token's RESOLVED color in the current theme — headless
  # Chrome here reports prefers-color-scheme: dark, so hardcoded rgb
  # literals would silently assume a theme. A probe element carrying
  # `var(token)` resolves to the same value the CSS rule sees.
  def token_color(token_name)
    page.evaluate_script(<<~JS, token_name)
      (function(tokenName) {
        const el = document.createElement('div');
        el.style.color = 'var(' + tokenName + ')';
        document.body.appendChild(el);
        const c = getComputedStyle(el).color;
        el.remove();
        return c;
      })(arguments[0])
    JS
  end

  describe 'flexible columns (mockup .col flex 1 1 0 / min 250 / max 360)' do
    it 'columns share the available width instead of staying at the fixed 280px' do
      visit board_path(board)

      widths = page.all('.column[data-id]').map { |el| el['offsetWidth'].to_i }
      expect(widths.size).to eq(3)
      expect(widths).to all(be_between(250, 360))
      # Uses the available width: at 1400x900 each of the 3 columns is well
      # past the old fixed 280px.
      expect(widths).to all(be > 300)
    end

    it 'a lone column grows to the 360px cap' do
      board.columns.where.not(name: 'To Do').destroy_all

      visit board_path(board)

      expect(page.all('.column[data-id]').size).to eq(1)
      expect(page.first('.column[data-id]')['offsetWidth'].to_i).to eq(360)
    end
  end

  describe 'column header bottom rule keyed by the column name' do
    it 'paints accent for "In Progress", success for "Done", muted otherwise' do
      visit board_path(board)

      expect(header_rule('To Do')).to include('borderBottomWidth' => '3px', 'borderBottomStyle' => 'solid')
      expect(header_rule('To Do')['borderBottomColor']).to eq(token_color('--color-muted'))
      expect(header_rule('In Progress')['borderBottomColor']).to eq(token_color('--color-accent'))
      expect(header_rule('Done')['borderBottomColor']).to eq(token_color('--color-success-strong'))
    end

    def header_rule(column_name)
      header = find('.column', text: column_name).find('.column__header')
      computed_style(header, %w[borderBottomWidth borderBottomStyle borderBottomColor])
    end
  end

  describe 'roomier cards' do
    it 'wraps a long card name instead of cutting it with ellipsis' do
      long_name = 'Ordenar apuntes de Rails 8 y revisar la guía completa de migraciones de Active Record paso a paso'
      task = create(:task, column: todo, name: long_name)

      visit board_path(board)

      name_el = find(".task-card[data-id='#{task.id}'] .task-card__name")
      expect(computed_style(name_el, ['whiteSpace'])['whiteSpace']).to eq('normal')
      # At ~341px column width this name needs more than one ~17px line — the
      # old nowrap/ellipsis rendering stayed at a single line height.
      expect(name_el['offsetHeight'].to_i).to be >= 28
      card = find(".task-card[data-id='#{task.id}']")
      expect(name_el['offsetWidth'].to_i).to be <= card['offsetWidth'].to_i
    end

    it 'keeps the description clamped to 2 lines' do
      task = create(:task, column: todo, name: 'B', description: 'Palabra ' * 120)

      visit board_path(board)

      desc = find(".task-card[data-id='#{task.id}'] .task-card__description")
      expect(computed_style(desc, ['webkitLineClamp'])['webkitLineClamp']).to eq('2')
      expect(desc['scrollHeight'].to_i).to be > desc['clientHeight'].to_i
      # Two 12px lines fit in ~44px; more would mean the clamp is gone.
      expect(desc['clientHeight'].to_i).to be <= 44
    end

    it 'lifts the card with a hover shadow' do
      visit board_path(board)

      card = find(".task-card[data-id='#{task_a.id}']")
      expect(computed_style(card, ['boxShadow'])['boxShadow']).to include('0px 1px 2px')

      card.hover
      expect(computed_style(card, ['boxShadow'])['boxShadow']).to include('0px 4px 12px')
    end
  end

  describe '" + Agregar columna" in the board header (mockup .top)' do
    it 'renders the affordance next to the title, not at the end of the columns row' do
      visit board_path(board)

      header = find('.board-view__header')
      expect(header).to have_selector('.board-view__title', text: 'Sprint 12')
      expect(header).to have_selector('.column__add-trigger')
      # The columns row holds only real columns (the sortable list contract).
      expect(page).to have_selector('.board-view__columns .column[data-id]', count: 3)
    end

    it 'still appends a created column at the end of the row and resets the header affordance' do
      visit board_path(board)

      find('.board-view__header .column__add-trigger').click
      field = find('.board-view__header .column__add-form .inline-form__input')
      field.set('Review')
      field.send_keys(:enter)

      expect(page).to have_selector('.column__name', text: 'Review')
      expect(page.all('.column__name').map(&:text).last).to eq('Review')
      expect(page).to have_selector('.board-view__header .column__add-trigger')
    end
  end

  describe 'columns stack on narrow screens (mockup @media 700px, container query minding the sidebar)' do
    it 'stacks the columns when the board area is under ~700px wide, and restores the row when wide' do
      visit board_path(board)

      page.driver.browser.manage.window.resize_to(900, 900)

      expect(columns_flex_direction).to eq('column')
      column = page.first('.column[data-id]')
      expect(column['offsetWidth'].to_i).to be > 400

      page.driver.browser.manage.window.resize_to(1400, 900)

      expect(columns_flex_direction).to eq('row')
    end

    def columns_flex_direction
      page.evaluate_script(
        "getComputedStyle(document.querySelector('.board-view__columns')).flexDirection"
      )
    end
  end
end
