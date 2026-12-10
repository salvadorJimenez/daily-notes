# frozen_string_literal: true

require 'rails_helper'

# Brakeman (VerbConfusion): a HEAD request is routed like GET but
# `request.get?` is false for it. The "which page am I on" rule behind the
# sidebar highlight (SidebarNavigable#sidebar_current?) must treat HEAD like GET.
RSpec.describe SidebarNavigable do
  # ApplicationController already includes SidebarNavigable; no callback runs here.
  let(:controller_class) { Class.new(ApplicationController) }

  def controller_for(method:, path: '/notes/5', referer: nil)
    env = { 'REQUEST_METHOD' => method, 'PATH_INFO' => path, 'HTTP_HOST' => 'www.example.com' }
    env['HTTP_REFERER'] = referer if referer

    controller_class.new.tap { |instance| instance.send(:set_request!, ActionDispatch::TestRequest.create(env)) }
  end

  it 'compares a GET against its own request path' do
    controller = controller_for(method: 'GET')

    expect(controller.send(:sidebar_current?, '/notes/5')).to be(true)
    expect(controller.send(:sidebar_current?, '/notes/6')).to be(false)
  end

  it 'treats HEAD like GET (it is routed to the same action)' do
    controller = controller_for(method: 'HEAD')

    expect(controller.send(:sidebar_current?, '/notes/5')).to be(true)
  end

  it 'uses the same-host referer for a write request that re-renders sidebar rows' do
    controller = controller_for(method: 'PATCH', path: '/notes/9', referer: 'http://www.example.com/notes/5')

    expect(controller.send(:sidebar_current?, '/notes/5')).to be(true)
    expect(controller.send(:sidebar_current?, '/notes/9')).to be(false)
  end

  it 'ignores a referer from another host' do
    controller = controller_for(method: 'PATCH', path: '/notes/9', referer: 'http://evil.test/notes/5')

    expect(controller.send(:sidebar_current?, '/notes/5')).to be(false)
  end
end
