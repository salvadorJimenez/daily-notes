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
pin '@tiptap/core', to: '@tiptap--core.js', preload: false # @3.35.2
pin '@tiptap/extension-bold', to: '@tiptap--extension-bold.js', preload: false # @3.35.2
pin '@tiptap/starter-kit', to: '@tiptap--starter-kit.js', preload: false # @3.35.2
pin '@tiptap/extension-blockquote', to: '@tiptap--extension-blockquote.js', preload: false # @3.35.2
pin '@tiptap/extension-code', to: '@tiptap--extension-code.js', preload: false # @3.35.2
pin '@tiptap/extension-code-block', to: '@tiptap--extension-code-block.js', preload: false # @3.35.2
pin '@tiptap/extension-document', to: '@tiptap--extension-document.js', preload: false # @3.35.2
pin '@tiptap/extension-hard-break', to: '@tiptap--extension-hard-break.js', preload: false # @3.35.2
pin '@tiptap/extension-heading', to: '@tiptap--extension-heading.js', preload: false # @3.35.2
pin '@tiptap/extension-horizontal-rule', to: '@tiptap--extension-horizontal-rule.js', preload: false # @3.35.2
pin '@tiptap/extension-italic', to: '@tiptap--extension-italic.js', preload: false # @3.35.2
pin '@tiptap/extension-link', to: '@tiptap--extension-link.js', preload: false # @3.35.2
pin '@tiptap/extension-list', to: '@tiptap--extension-list.js', preload: false # @3.35.2
pin '@tiptap/extension-paragraph', to: '@tiptap--extension-paragraph.js', preload: false # @3.35.2
pin '@tiptap/extension-strike', to: '@tiptap--extension-strike.js', preload: false # @3.35.2
pin '@tiptap/extension-text', to: '@tiptap--extension-text.js', preload: false # @3.35.2
pin '@tiptap/extension-underline', to: '@tiptap--extension-underline.js', preload: false # @3.35.2
pin '@tiptap/extensions', to: '@tiptap--extensions.js', preload: false # @3.35.2
pin '@tiptap/pm/commands', to: '@tiptap--pm--commands.js', preload: false # @3.35.2
pin '@tiptap/pm/dropcursor', to: '@tiptap--pm--dropcursor.js', preload: false # @3.35.2
pin '@tiptap/pm/gapcursor', to: '@tiptap--pm--gapcursor.js', preload: false # @3.35.2
pin '@tiptap/pm/history', to: '@tiptap--pm--history.js', preload: false # @3.35.2
pin '@tiptap/pm/keymap', to: '@tiptap--pm--keymap.js', preload: false # @3.35.2
pin '@tiptap/pm/model', to: '@tiptap--pm--model.js', preload: false # @3.35.2
pin '@tiptap/pm/schema-list', to: '@tiptap--pm--schema-list.js', preload: false # @3.35.2
pin '@tiptap/pm/state', to: '@tiptap--pm--state.js', preload: false # @3.35.2
pin '@tiptap/pm/transform', to: '@tiptap--pm--transform.js', preload: false # @3.35.2
pin '@tiptap/pm/view', to: '@tiptap--pm--view.js', preload: false # @3.35.2
pin 'linkifyjs', preload: false # @4.4.0
pin 'orderedmap', preload: false # @2.1.1
pin 'prosemirror-commands', preload: false # @1.7.2
pin 'prosemirror-dropcursor', preload: false # @1.8.4
pin 'prosemirror-gapcursor', preload: false # @1.4.1
pin 'prosemirror-history', preload: false # @1.5.3
pin 'prosemirror-keymap', preload: false # @1.2.3
pin 'prosemirror-model', preload: false # @1.25.13
pin 'prosemirror-schema-list', preload: false # @1.6.1
pin 'prosemirror-state', preload: false # @1.4.4
pin 'prosemirror-transform', preload: false # @1.12.8
pin 'prosemirror-view', preload: false # @1.44.2
pin 'rope-sequence', preload: false # @1.3.4
pin 'w3c-keyname', preload: false # @2.2.8
pin '@tiptap/core/jsx-runtime', to: '@tiptap--core--jsx-runtime.js', preload: false # @3.35.2
