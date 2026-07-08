# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ApplicationHelper, type: :helper do
  describe '#icon' do
    it 'renders the inline SVG partial for a known icon name' do
      expect(helper.icon('mail')).to include('<svg')
    end

    it 'forwards class: onto the rendered SVG element' do
      expect(helper.icon('mail', class: 'w-4 h-4')).to match(/<svg[^>]*class="w-4 h-4"/)
    end

    it 'raises for an unknown icon name' do
      expect { helper.icon('not-a-real-icon') }.to raise_error(ActionView::MissingTemplate)
    end
  end
end
