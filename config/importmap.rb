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
pin '@tiptap/core', to: '@tiptap--core.js' # @3.35.2
pin '@tiptap/extension-bold', to: '@tiptap--extension-bold.js' # @3.35.2
pin '@tiptap/starter-kit', to: '@tiptap--starter-kit.js' # @3.35.2
pin '@tiptap/extension-blockquote', to: '@tiptap--extension-blockquote.js' # @3.35.2
pin '@tiptap/extension-code', to: '@tiptap--extension-code.js' # @3.35.2
pin '@tiptap/extension-code-block', to: '@tiptap--extension-code-block.js' # @3.35.2
pin '@tiptap/extension-document', to: '@tiptap--extension-document.js' # @3.35.2
pin '@tiptap/extension-hard-break', to: '@tiptap--extension-hard-break.js' # @3.35.2
pin '@tiptap/extension-heading', to: '@tiptap--extension-heading.js' # @3.35.2
pin '@tiptap/extension-horizontal-rule', to: '@tiptap--extension-horizontal-rule.js' # @3.35.2
pin '@tiptap/extension-italic', to: '@tiptap--extension-italic.js' # @3.35.2
pin '@tiptap/extension-link', to: '@tiptap--extension-link.js' # @3.35.2
pin '@tiptap/extension-list', to: '@tiptap--extension-list.js' # @3.35.2
pin '@tiptap/extension-paragraph', to: '@tiptap--extension-paragraph.js' # @3.35.2
pin '@tiptap/extension-strike', to: '@tiptap--extension-strike.js' # @3.35.2
pin '@tiptap/extension-text', to: '@tiptap--extension-text.js' # @3.35.2
pin '@tiptap/extension-underline', to: '@tiptap--extension-underline.js' # @3.35.2
pin '@tiptap/extensions', to: '@tiptap--extensions.js' # @3.35.2
pin '@tiptap/pm/commands', to: '@tiptap--pm--commands.js' # @3.35.2
pin '@tiptap/pm/dropcursor', to: '@tiptap--pm--dropcursor.js' # @3.35.2
pin '@tiptap/pm/gapcursor', to: '@tiptap--pm--gapcursor.js' # @3.35.2
pin '@tiptap/pm/history', to: '@tiptap--pm--history.js' # @3.35.2
pin '@tiptap/pm/keymap', to: '@tiptap--pm--keymap.js' # @3.35.2
pin '@tiptap/pm/model', to: '@tiptap--pm--model.js' # @3.35.2
pin '@tiptap/pm/schema-list', to: '@tiptap--pm--schema-list.js' # @3.35.2
pin '@tiptap/pm/state', to: '@tiptap--pm--state.js' # @3.35.2
pin '@tiptap/pm/transform', to: '@tiptap--pm--transform.js' # @3.35.2
pin '@tiptap/pm/view', to: '@tiptap--pm--view.js' # @3.35.2
pin 'linkifyjs' # @4.4.0
pin 'orderedmap' # @2.1.1
pin 'prosemirror-commands' # @1.7.2
pin 'prosemirror-dropcursor' # @1.8.4
pin 'prosemirror-gapcursor' # @1.4.1
pin 'prosemirror-history' # @1.5.3
pin 'prosemirror-keymap' # @1.2.3
pin 'prosemirror-model' # @1.25.13
pin 'prosemirror-schema-list' # @1.6.1
pin 'prosemirror-state' # @1.4.4
pin 'prosemirror-transform' # @1.12.8
pin 'prosemirror-view' # @1.44.2
pin 'rope-sequence' # @1.3.4
pin 'w3c-keyname' # @2.2.8
pin '@tiptap/core/jsx-runtime', to: '@tiptap--core--jsx-runtime.js' # @3.35.2
