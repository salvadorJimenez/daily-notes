# frozen_string_literal: true

# Pin npm packages by running ./bin/importmap

pin 'application'
pin '@hotwired/stimulus', to: 'stimulus.min.js'
pin '@hotwired/stimulus-loading', to: 'stimulus-loading.js'
pin_all_from 'app/javascript/controllers', under: 'controllers'
# WU4 (block CRUD): the `turbo-rails` gem's server-side helpers
# (`turbo_frame_tag`/`turbo_stream`) were already in use since PR3, but no
# WU before this one actually needed client-side Turbo Drive/Frames/Streams
# — WU1-3 only ever server-rendered plain HTML. Click-to-edit is the first
# feature that needs the JS half wired up.
pin '@hotwired/turbo-rails', to: '@hotwired--turbo-rails.js' # @8.0.23
pin '@hotwired/turbo', to: '@hotwired--turbo.js' # @8.0.23
pin '@rails/actioncable/src', to: '@rails--actioncable--src.js' # @8.1.300
pin 'sortablejs' # @1.15.7
