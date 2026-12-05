# frozen_string_literal: true

require 'csv'
require 'nokogiri'
require 'cgi'
require 'active_support/core_ext/string/inflections'
require_relative 'wiki_client'

# scrapers/basic_scraper.rb
class BasicScraper
  # Fetched through the wiki API (see WikiClient); raises if the wiki stays unreachable, so a run
  # never writes partial data.
  def self.doc(url)
    Nokogiri::HTML(WikiClient.page_html(url))
  end

  def self.data_by_data_tag(element)
    return unless element

    search = element.search('.pi-data-value').first
    return unless search

    listed_search = search.search('ul li')
    if listed_search.first
      result = listed_search.map(&:text)
    elsif search
      result = [search.inner_text]
    end

    zitation_regex = /\[((\d*)|(\w+(\s\w+)*))\]/ # e.g. [1] or [1 2 3] or [a] or [a b c]
    result.map { |r| r.strip.gsub(zitation_regex, '').gsub("\t", '').gsub("\n", '').gsub('"', "'") }
  end
end
