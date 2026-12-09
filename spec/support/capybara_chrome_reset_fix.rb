# frozen_string_literal: true

# Workaround for Capybara 3.40.0 + recent Chrome (observed on Chrome 158).
#
# `Capybara::Selenium::Driver::ChromeDriver#reset!` ends with
# `Storage.clearDataForOrigin(origin: '*', ...)`. Recent Chrome builds reject
# the `*` wildcard (`invalid argument: * is not a valid URL`), which raises in
# the teardown of every system spec whose session ends with cookies set and
# fails the example even though its assertions passed.
#
# Cookies are the only storage type Capybara asks to clear here
# (`clear_all_storage?` is off by default), and `Network.clearBrowserCookies`
# clears them for the whole browser without needing an origin.
#
# Remove this file once Capybara ships a release that no longer sends the
# wildcard origin.
module CapybaraChromeResetFix
  def execute_cdp(cmd, **params)
    return super('Network.clearBrowserCookies') if cmd == 'Storage.clearDataForOrigin' && params[:origin] == '*'

    super
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeResetFix)
