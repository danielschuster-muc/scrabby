# frozen_string_literal: true

require 'csv'
require 'nokogiri'
require 'English'

require './scrapers/character_scraper'
require './scrapers/potion_scraper'
require './scrapers/spell_scraper'
require './scrapers/data_check'

base_url = 'https://harrypotter.fandom.com'

# Write progress immediately; without this, output in CI is buffered and only shows up at the end
$stdout.sync = true

namespace :scrabby do
  desc 'Scrape characters from the Harry Potter Wiki'
  task :characters do
    puts 'Start scraping characters...'

    character_links = []
    genders = %w[Females Males Individuals_of_unknown_gender Individuals_of_unknown_or_undetermined_gender]
    genders.each do |gender|
      scrape_character_links(gender, character_links)
    end

    characters = []
    character_links.sort!.each do |url|
      characters << CharacterScraper.scrape_page(url, characters)
    end

    characters.compact!
    abort 'No characters scraped, keeping existing data/characters.csv' if characters.empty?

    CSV.open('data/characters.csv', 'w') do |csv|
      csv << characters.first.keys
      characters.each { |character| csv << character.values }
    end

    puts "Scraped #{characters.count} characters!"
  end

  desc 'Scrape potions from the Harry Potter Wiki'
  task :potions do
    puts 'Start scraping potions...'

    potion_links = []
    scrape_potion_links(base_url, potion_links)

    potions = []
    potion_links.sort!.each do |url|
      potions << PotionScraper.scrape_page(url, potions)
    end

    potions.compact!
    abort 'No potions scraped, keeping existing data/potions.csv' if potions.empty?

    CSV.open('data/potions.csv', 'w') do |csv|
      csv << potions.first.keys
      potions.each { |potion| csv << potion.values }
    end
  end

  desc 'Scrape spells from the Harry Potter Wiki'
  task :spells do
    puts 'Start scraping spells...'

    spell_links = []
    scrape_spell_links(base_url, spell_links)

    spells = []
    spell_links.sort!.each do |url|
      spells << SpellScraper.scrape_page(url, spells)
    end

    spells.compact!
    abort 'No spells scraped, keeping existing data/spells.csv' if spells.empty?

    CSV.open('data/spells.csv', 'w') do |csv|
      csv << spells.first.keys
      spells.each { |spell| csv << spell.values }
    end
  end

  desc 'Check a scraped CSV against the committed version and report whether it is safe to auto-merge'
  task :check_data, [:name] do |_, args|
    name = args.fetch(:name)
    old_csv = `git show HEAD:data/#{name}.csv`
    abort "Could not read committed data/#{name}.csv" unless $CHILD_STATUS.success?

    check = DataCheck.new(old_csv, File.read("data/#{name}.csv"))
    puts check.summary

    File.write(ENV['GITHUB_OUTPUT'], "safe=#{check.safe?}\nsummary=#{check.summary}\n", mode: 'a') if ENV['GITHUB_OUTPUT']
    File.write(ENV['GITHUB_STEP_SUMMARY'], "#{check.summary}\n", mode: 'a') if ENV['GITHUB_STEP_SUMMARY']
  end
end

def scrape_character_links(category, links)
  WikiClient.category_member_urls(category).each do |character_link|
    links << character_link unless links.include?(character_link)
  end
end

def scrape_potion_links(base_url, links)
  doc = Nokogiri::HTML(WikiClient.page_html("#{base_url}/wiki/List_of_potions"))

  doc.search('div.wds-tab__content > ul > li > a').each do |element|
    potion_link = CGI.unescape(base_url + element.attribute('href').value)
    links << potion_link unless links.include?(potion_link)
  end

  doc.search('div.wds-tab__content > li > a').each do |element|
    potion_link = CGI.unescape(base_url + element.attribute('href').value)
    links << potion_link unless links.include?(potion_link)
  end
end

def scrape_spell_links(base_url, links)
  doc = Nokogiri::HTML(WikiClient.page_html("#{base_url}/wiki/List_of_spells"))

  doc.search('.wds-tab__content > h3 > span a').each do |element|
    spell_link = base_url + element.attribute('href').value
    links << spell_link unless links.include?(spell_link)
  end
end
