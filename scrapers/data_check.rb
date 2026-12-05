# frozen_string_literal: true

require 'csv'

# scrapers/data_check.rb
#
# Compares a freshly scraped CSV with the previous version and decides whether the change looks like
# normal wiki edits (safe to merge automatically) or like a scraping problem (needs a human review).
class DataCheck
  MAX_REMOVED_RATIO = Float(ENV.fetch('SCRABBY_MAX_REMOVED_RATIO', '0.05'))
  MAX_ADDED_RATIO = Float(ENV.fetch('SCRABBY_MAX_ADDED_RATIO', '0.25'))
  MAX_FILLED_DROP_RATIO = Float(ENV.fetch('SCRABBY_MAX_FILLED_DROP_RATIO', '0.05'))

  attr_reader :problems, :stats

  def initialize(old_csv, new_csv)
    @old = CSV.parse(old_csv, headers: true)
    @new = CSV.parse(new_csv, headers: true)
    @problems = []
    @stats = {}
    check
  end

  def safe?
    problems.empty?
  end

  def summary
    counts = "#{stats[:old_rows]} -> #{stats[:new_rows]} rows (+#{stats[:added]} / -#{stats[:removed]}, " \
             "#{stats[:changed]} changed)"
    safe? ? "Safe to merge: #{counts}" : "Needs review: #{counts}. #{problems.join('; ')}"
  end

  private

  def check
    old_slugs = @old.map { |row| row['slug'] }
    new_slugs = @new.map { |row| row['slug'] }
    old_by_slug = @old.to_h { |row| [row['slug'], row.to_h] }
    kept = @new.select { |row| old_by_slug.key?(row['slug']) }

    @stats = {
      old_rows: @old.size, new_rows: @new.size,
      added: (new_slugs - old_slugs).size, removed: (old_slugs - new_slugs).size,
      changed: kept.count { |row| row.to_h != old_by_slug[row['slug']] }
    }

    if @new.headers != @old.headers
      problems << "header changed from #{@old.headers.join(',')} to #{@new.headers.join(',')}"
    end
    return problems << 'previous data is empty' if @old.empty?
    return problems << 'new data is empty' if @new.empty?

    duplicates = new_slugs.tally.select { |_, count| count > 1 }.keys
    problems << "duplicate slugs: #{duplicates.first(10).join(', ')}" if duplicates.any?

    removed_ratio = stats[:removed].fdiv(@old.size)
    if removed_ratio > MAX_REMOVED_RATIO
      problems << "#{percent(removed_ratio)} of rows removed (limit #{percent(MAX_REMOVED_RATIO)})"
    end

    added_ratio = stats[:added].fdiv(@old.size)
    problems << "#{percent(added_ratio)} rows added (limit #{percent(MAX_ADDED_RATIO)})" if added_ratio > MAX_ADDED_RATIO

    old_filled = kept.sum { |row| filled(old_by_slug[row['slug']]) }
    new_filled = kept.sum { |row| filled(row.to_h) }
    filled_drop = old_filled.zero? ? 0 : 1 - new_filled.fdiv(old_filled)
    return unless filled_drop > MAX_FILLED_DROP_RATIO

    problems << "#{percent(filled_drop)} fewer filled fields in existing rows (limit #{percent(MAX_FILLED_DROP_RATIO)})"
  end

  def filled(row)
    row.except('name', 'slug', 'wiki').count { |_, value| !value.nil? && !value.strip.empty? && value != '{}' }
  end

  def percent(ratio)
    format('%.1f%%', ratio * 100)
  end
end
