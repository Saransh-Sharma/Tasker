#!/usr/bin/env ruby
# frozen_string_literal: true

# Copy inventory (DESIGN.md "Voice and copy").
#
# Lists the text a person reads, one row per literal, and prints the numbers
# the copy rewrite is measured by. copy_scanner.rb finds the strings and works
# out what each one is for (its role); each role has a word budget. It is a
# heuristic and does not compile anything.
#
# Usage:
#   ruby scripts/copy_inventory.rb                       # whole app, summary
#   ruby scripts/copy_inventory.rb LifeBoard/Features/Home
#   ruby scripts/copy_inventory.rb --csv out.csv [paths…] # also write rows
#   ruby scripts/copy_inventory.rb --flagged [paths…]    # print flagged rows
#
# `kind` is how the string is written (button, localized, returned …); `role`
# is what it is for, and sets the budget. The CSV keeps its original columns
# and appends `role` and `budget`.

require 'csv'
require 'pathname'
require_relative 'copy_scanner'

ROOT = CopyScanner::ROOT
BUDGET = CopyScanner::BUDGET

# The call shape a role is written in when the scanner found no plainer one.
ROLE_KINDS = {
  'section' => 'title', 'receipt' => 'text', 'notification-title' => 'title', 'notification-body' => 'text',
  'empty-title' => 'title', 'empty-body' => 'support', 'error' => 'text', 'label' => 'text', 'body' => 'text'
}.freeze

MINOR = %w[a an and as at by for in of on or the to with vs via].freeze
PROPER = %w[Eva LifeBoard Apple Health Reminders Calendar iPhone iPad Mac Watch Today Tomorrow
            Someday Inbox Backlog Later Face ID iCloud Siri Shortcuts Spotlight Focus XP
            Home Plan Track Insights Settings Journal OpenAI].freeze

def words(text)
  CopyScanner.plain(text, 'X').split(/\s+/).reject(&:empty?)
end

def title_case?(text)
  significant = words(text).reject { |w| MINOR.include?(w.downcase) || PROPER.include?(w.gsub(/\W/, '')) }
  significant.size >= 2 && significant.drop(1).all? { |w| w =~ /\A\p{Lu}/ }
end

def flags(role, raw)
  text = CopyScanner.plain(raw)
  found = []
  found << 'over-budget' if CopyScanner.word_count(raw) > BUDGET.fetch(role)
  found << 'voice-smell' if text =~ CopyVoiceRules::VOICE_SMELL_PATTERN
  found << 'disclaimer' if text =~ CopyVoiceRules::DISCLAIMER_PATTERN
  found << 'ui-jargon' if text =~ CopyVoiceRules::UI_JARGON_PATTERN
  found << 'EVA' if text =~ /\bEVA\b/
  found << 'ascii-ellipsis' if text.include?('...')
  found << 'em-dash' if text =~ /[\p{L}\p{N}.,] ?\u2014 ?[\p{L}\p{N}]/
  found << 'title-case' if %w[button title section].include?(role) && title_case?(raw)
  found << 'please' if text =~ /\bplease\b/i
  CopyVoiceRules::RATCHETED_PATTERNS.each { |rule, pattern| found << rule if text =~ pattern }
  found
end

args = ARGV.dup
csv_path = (i = args.index('--csv')) ? args.slice!(i, 2).last : nil
show_flagged = args.delete('--flagged')
scopes = args.map { |a| ROOT.join(a).expand_path.to_s }

rows = CopyScanner.files(scopes).flat_map do |path|
  relative = Pathname.new(path).relative_path_from(ROOT).to_s
  CopyScanner.scan(File.read(path, encoding: 'UTF-8')).map do |found|
    { file: relative, line: found.line, kind: found.shape || ROLE_KINDS.fetch(found.role, found.role),
      role: found.role, text: found.text, words: CopyScanner.word_count(found.text), flags: flags(found.role, found.text) }
  end
end

if csv_path
  CSV.open(csv_path, 'w') do |csv|
    csv << %w[file line kind words flags text role budget]
    rows.each { |r| csv << [r[:file], r[:line], r[:kind], r[:words], r[:flags].join(' '), r[:text], r[:role], BUDGET.fetch(r[:role])] }
  end
  puts "Wrote #{rows.size} rows to #{csv_path}"
end

if show_flagged
  rows.reject { |r| r[:flags].empty? }.each do |r|
    puts "#{r[:file]}:#{r[:line]}\t#{r[:kind]}\t[#{r[:flags].join(', ')}]\t#{r[:text]}"
  end
end

total = rows.size
mean = total.zero? ? 0 : rows.sum { |r| r[:words] } / total.to_f
flag_counts = Hash.new(0)
rows.each { |r| r[:flags].each { |f| flag_counts[f] += 1 } }
by_kind = rows.group_by { |r| r[:kind] }.transform_values(&:size)

puts "Copy inventory#{scopes.empty? ? '' : " (#{args.join(', ')})"}"
puts "  strings            #{total}"
puts "  mean words         #{format('%.2f', mean)}"
puts "  over 10 words      #{rows.count { |r| r[:words] > 10 }}"
puts "  by kind            #{by_kind.sort.map { |k, v| "#{k} #{v}" }.join(' · ')}"
puts "  flags              #{flag_counts.sort.map { |k, v| "#{k} #{v}" }.join(' · ')}"

def median(numbers)
  return 0 if numbers.empty?

  sorted = numbers.sort
  middle = sorted.size / 2
  sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0
end

puts
puts format('  %-20s %7s %8s %6s %7s %12s', 'role', 'count', 'median', 'max', 'budget', 'over budget')
CopyScanner::ROLES.each do |role|
  counts = rows.select { |r| r[:role] == role }.map { |r| r[:words] }
  puts format('  %-20s %7d %8g %6d %7d %12d', role, counts.size, median(counts), counts.max || 0,
              BUDGET.fetch(role), counts.count { |count| count > BUDGET.fetch(role) })
end
