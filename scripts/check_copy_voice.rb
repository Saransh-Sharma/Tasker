#!/usr/bin/env ruby
# frozen_string_literal: true

# Copy voice ratchet (DESIGN.md "Voice and copy").
#
# Checks every string a person reads (copy_scanner.rb finds them) against word
# lists and length budgets. Violations that existed when the ratchet began are
# listed in scripts/copy-voice-baseline.tsv, one line each: rule, file, string.
# There are no line numbers, so moving code does not disturb it.
#
# It fails when a violation is not in the baseline: rewrite the string. It also
# fails when a baseline line no longer matches anything: delete that line, or
# run --prune, which only ever removes lines. Never add a line to the baseline.
#
# Word rules (lists in copy_voice_rules.rb, `RATCHETED`)
#   reassurance          "don't worry", "take your time"
#   aphorism             "small steps", "progress, not perfection"
#   assistant-speak      "I can help", "let me", "feel free"
#   hedging              "it seems", "you may want to", "perhaps"
#   gesture              "tap to", "swipe to", "press and hold to"
#   banned-word          "overdue", "set aside" (glossary)
#   ascii-ellipsis       "..." where "…" belongs
#   straight-apostrophe  ' where ’ belongs
#
# Length rules (words; an interpolation counts as one)
#   length-button 3 · length-title 5 (also section, empty-state and notification
#   titles) · length-notification-body 12 · length-receipt 6 · length-any 15
#
# Consent, privacy and data-loss text may exceed a length budget. Mark it on
# the same line or the line above, with the reason:
#   // copy:allow(length) consent: names everything that leaves the phone
# Exceptions to a word rule go in `CopyVoiceRules::ALLOWED`, with a reason.
#
# Usage:
#   ruby scripts/check_copy_voice.rb                 # whole app (CI)
#   ruby scripts/check_copy_voice.rb --prune         # drop baseline lines that are fixed
#   ruby scripts/check_copy_voice.rb --files a.swift # only these files; any path

require_relative 'copy_scanner'

ROOT = CopyScanner::ROOT
BASELINE = ROOT.join('scripts', 'copy-voice-baseline.tsv')

LENGTH_RULES = {
  'button' => ['length-button', 3],
  'title' => ['length-title', 5], 'section' => ['length-title', 5],
  'empty-title' => ['length-title', 5], 'notification-title' => ['length-title', 5],
  'notification-body' => ['length-notification-body', 12],
  'receipt' => ['length-receipt', 6]
}.freeze
LENGTH_ANY = ['length-any', 15].freeze

WORD_RULES = CopyVoiceRules::RATCHETED_PATTERNS.merge(
  'ascii-ellipsis' => CopyVoiceRules::ASCII_ELLIPSIS_PATTERN,
  'straight-apostrophe' => /(?<=[\p{L}\p{N}])'|'(?=\p{L})/
).freeze
RULES = WORD_RULES.keys + %w[length-button length-title length-notification-body length-receipt length-any]

Violation = Struct.new(:rule, :file, :text, :line, :note) do
  def key
    [rule, file, text.gsub(/\s+/, ' ').strip]
  end
end

def violations(path, relative)
  CopyScanner.scan(File.read(path, encoding: 'UTF-8')).flat_map do |found|
    text = CopyScanner.plain(found.text)
    broken = WORD_RULES.select { |_, pattern| text =~ pattern }
                       .map { |rule, pattern| [rule, "“#{text[pattern]}”"] }
    count = CopyScanner.word_count(found.text)
    rule, limit = [LENGTH_RULES[found.role], LENGTH_ANY].compact.find { |_, most| count > most }
    broken << [rule, "#{count} words, #{found.role} allows #{limit}"] if rule && !found.allow_length

    broken.reject { |name, _| CopyVoiceRules.allowed?(relative, name) }
          .map { |name, note| Violation.new(name, relative, found.text, found.line, note) }
  end
end

def relative(path)
  Pathname.new(path).expand_path.relative_path_from(ROOT).to_s
end

only = (at = ARGV.index('--files')) ? ARGV.drop(at + 1) : nil
abort 'usage: ruby scripts/check_copy_voice.rb [--prune | --files path…]' if only ? only.empty? : !(ARGV - ['--prune']).empty?

current = (only || CopyScanner.files).flat_map { |path| violations(path, relative(path)) }

rows = BASELINE.exist? ? BASELINE.readlines(chomp: true, encoding: 'UTF-8') : []
entries = rows.reject { |row| row.start_with?('#') || row.strip.empty? }.map { |row| row.split("\t", 3) }
entries.select! { |_, file, _| only.any? { |path| relative(path) == file } } if only

# The same string twice in a file is two violations and two baseline lines.
unused = Hash.new(0)
entries.each { |entry| unused[entry] += 1 }
fresh = current.reject { |violation| unused[violation.key].positive? && (unused[violation.key] -= 1) }
fixed = unused.select { |_, count| count.positive? }

if ARGV.include?('--prune')
  kept = rows.reject do |row|
    entry = row.split("\t", 3)
    fixed.fetch(entry, 0).positive? && (fixed[entry] -= 1)
  end
  BASELINE.write(kept.join("\n") + "\n")
  puts "Removed #{rows.size - kept.size} fixed lines from #{relative(BASELINE)}"
  fixed = {}
end

fresh.each do |violation|
  puts "❌ #{violation.rule}: #{violation.file}:#{violation.line} #{violation.note} — \"#{violation.text}\""
end
puts "   Rewrite these (DESIGN.md \"Voice and copy\"). Do not add them to #{relative(BASELINE)}." unless fresh.empty?

fixed.each do |(rule, file, text), count|
  puts "⬇️  #{rule}: #{file} no longer has \"#{text}\"#{count > 1 ? " (#{count} lines)" : ''}"
end
puts "   Delete these lines from #{relative(BASELINE)}, or run: ruby scripts/check_copy_voice.rb --prune" unless fixed.empty?

puts "Copy voice: #{RULES.map { |rule| "#{rule} #{current.count { |v| v.rule == rule }}" }.join(' · ')}"
exit(fresh.empty? && fixed.empty? ? 0 : 1)
