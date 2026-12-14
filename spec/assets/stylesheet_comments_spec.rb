# frozen_string_literal: true

require 'rails_helper'

# continuous-editor T4 guard: CSS has NO line comments — a `//` inside a
# stylesheet is a parse error whose error recovery silently DROPS the rule
# around it (observed: the whole `.note-editor__slash-menu` rule vanished
# and the menu rendered unstyled). No stylesheet may contain a `//` outside
# a string literal, outside a url(...) token and outside a /* */ comment —
# ANYWHERE on a line, not only at the line start (a trailing `//` after a
# declaration drops the NEXT declaration too).
#
# Set SPEC_STYLESHEETS_DIR to scan a scratch copy instead of the repository
# (used to prove this spec goes red against a bad comment without touching
# the repo). The scanner itself is exposed as a module method so the
# per-case examples below can feed it inline content.
RSpec.describe 'stylesheet comments guard' do
  it 'keeps // comments out of every stylesheet (including subfolders)' do
    dir = ENV['SPEC_STYLESHEETS_DIR'].presence || Rails.root.join('app/assets/stylesheets').to_s

    offenders = Dir.glob(File.join(dir, '**/*.css')).flat_map { |path| StylesheetCommentsScanner.offending_lines(path) }

    expect(offenders).to be_empty
  end

  {
    'a trailing // after a declaration' => "p { color: red; // x\n  margin: 0; }",
    'a trailing // after a rule' => "/* x */ // y\np { color: red; }",
    'a line-start // inside a rule' => "p {\n  // comment\n  color: red;\n}"
  }.each do |case_name, css|
    it "flags #{case_name}" do
      expect(offending_lines_for(css)).not_to be_empty
    end
  end

  {
    'a protocol-relative url split over lines' => "p {\n  background: url(\n    //cdn.example/x.png);\n}",
    'a // inside a string' => %(p::before { content: "a//b"; }),
    'a // inside a block comment' => "/* a//b */\np { color: red; }",
    'a url containing two slashes in one token' => 'p { background: url(https://cdn.example/x.png); }'
  }.each do |case_name, css|
    it "does not flag #{case_name}" do
      expect(offending_lines_for(css)).to be_empty
    end
  end

  def offending_lines_for(css)
    file = Tempfile.create(['stylesheet-guard', '.css'])
    file.write(css)
    file.close
    StylesheetCommentsScanner.offending_lines(file.path)
  ensure
    file&.close
    File.delete(file.path) if file && File.exist?(file.path)
  end
end

# The scanner extracted from the guard so examples can feed it inline CSS.
# Conservative on purpose: `//` counts as a comment start only outside
# strings, outside url(...) tokens and outside /* */ comments — anywhere on
# a line. The url token is tracked with a paren-depth flag opened only by a
# real `url(` word, so a multi-line url(... //cdn.example ...) and a
# protocol-relative URL never false-positive, while `//` in plain code (any
# position on the line) is caught.
#
# rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/MethodLength
module StylesheetCommentsScanner
  def self.offending_lines(path)
    state = { string: nil, comment: false, url_depth: 0, word: '' }
    offenders = []

    File.readlines(path).each_with_index do |line, index|
      offenders << "#{path}:#{index + 1}" if line_offends?(line, state)
    end

    offenders
  end

  # A line offends when a `//` occurs while we are in plain code (not in a
  # string, not in a url token, not in a block comment). The state is
  # evaluated DURING the scan so a mid-line `//` is caught.
  def self.line_offends?(line, state)
    prev_char = nil
    offends = false

    line.each_char do |char|
      if plain_code?(state)
        offends ||= prev_char == '/' && char == '/'
        enter_state(state, prev_char, char)
      else
        leave_state(state, prev_char, char)
      end
      # enter_state may have OPENED a token (url(), a string, a comment) at
      # this very char; re-evaluate with the fresh state before accumulating
      # the next-word buffer so the url token's contents never reach it.
      state[:word] = accumulate_word(state, char)
      prev_char = char
    end

    offends
  end

  # Accumulates the identifier preceding a possible `url(`; resets it on
  # any non-word character or inside any token (so `curl(` never matches
  # and url contents never leak in).
  def self.accumulate_word(state, char)
    return '' if !plain_code?(state) && !state[:string]
    return '' if state[:url_depth].positive? || state[:comment]
    return state[:word] if state[:string]

    char =~ /[A-Za-z]/ ? state[:word] + char : ''
  end

  def self.plain_code?(state)
    state[:string].nil? && state[:url_depth].zero? && !state[:comment]
  end

  def self.enter_state(state, prev_char, char)
    state[:comment] = true if prev_char == '/' && char == '*'
    state[:string] = char if ['"', "'"].include?(char)
    return unless char == '(' && prev_char == 'l' && state[:word].end_with?('rl')

    state[:url_depth] += 1
    state[:word] = ''
  end

  def self.leave_state(state, prev_char, char)
    state[:comment] = false if state[:comment] && prev_char == '*' && char == '/'
    state[:string] = nil if state[:string] && char == state[:string] && prev_char != '\\'
    state[:url_depth] -= 1 if state[:url_depth].positive? && char == ')'
  end
end
# rubocop:enable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/MethodLength
