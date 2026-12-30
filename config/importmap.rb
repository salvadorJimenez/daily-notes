# frozen_string_literal: true

# Pin npm packages by running ./bin/importmap

pin 'application'
pin 'board_reload'
pin 'failed_responses'
pin 'kept_edits'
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
# continuous-editor T2b (S3): the floating formatting bar. BubbleMenu
# overlays the editor with a small bar positioned over the text selection;
# it depends on floating-ui for the positioning and (via @tiptap/pm/tables)
# on prosemirror-tables for table-cell awareness — both vendored by the
# same `bin/importmap pin @tiptap/extension-bubble-menu@3.35.2` run.
# preload: false everywhere: importmap-rails preloads every pin on every
# page otherwise, and the editor modules are only ever imported
# dynamically by editor_controller.js on the note page (pinned by a
# system spec: a board page requests no tiptap/prosemirror module).
pin '@tiptap/extension-bubble-menu', to: '@tiptap--extension-bubble-menu.js', preload: false # @3.35.2
pin '@floating-ui/core', to: '@floating-ui--core.js', preload: false # @1.8.0
pin '@floating-ui/dom', to: '@floating-ui--dom.js', preload: false # @1.8.0
pin '@floating-ui/utils', to: '@floating-ui--utils.js', preload: false # @0.2.12
pin '@floating-ui/utils/dom', to: '@floating-ui--utils--dom.js', preload: false # @0.2.12
pin '@tiptap/pm/tables', to: '@tiptap--pm--tables.js', preload: false # @3.35.2
pin 'prosemirror-tables', preload: false # @1.8.5
# continuous-editor T4 (S6): the `/` slash menu. @tiptap/suggestion is the
# official Tiptap autocomplete plugin (same pin discipline: exact version,
# `preload: false` — every editor import stays dynamic, see
# editor_controller.js). Its runtime imports (@tiptap/core,
# @tiptap/pm/state, @tiptap/pm/view, @floating-ui/dom) are all vendored
# already. NOTE: `bin/importmap pin` re-resolves EVERY transitive pin and
# rewrites config/importmap.rb, so the pin line below is kept by hand
# (jspm re-resolution bumped prosemirror-transform/view to newer patch
# versions and stripped `preload: false` — restored; the vendored file
# itself came from the exact URL in its header).
pin '@tiptap/suggestion', to: '@tiptap--suggestion.js', preload: false # @3.35.2
# continuous-editor T5a (S4): the official Tiptap table extension (same pin
# discipline: exact version, `preload: false` — every editor import stays
# dynamic, see editor_controller.js). Its runtime imports (@tiptap/core,
# @tiptap/pm/state, @tiptap/pm/tables) are all vendored already. NOTE: the
# `bin/importmap pin` run re-resolves EVERY transitive pin and rewrites
# config/importmap.rb (it bumped prosemirror versions and stripped
# `preload: false` on the T4 run), so the file was downloaded through a
# scratch Importmap::Packager copy and the pin line below is kept by hand.
pin '@tiptap/extension-table', to: '@tiptap--extension-table.js', preload: false # @3.35.2
# The slash-command module (app/javascript/editor/slash_commands.js) is
# imported dynamically by editor_controller.js — preload: false keeps the
# whole editor bundle off every other page.
pin_all_from 'app/javascript/editor', under: 'editor', preload: false
