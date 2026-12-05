# frozen_string_literal: true

require 'cgi'
require 'json'
require 'net/http'
require 'uri'

# scrapers/wiki_client.rb
#
# Polite client for the Harry Potter Wiki's MediaWiki API (api.php).
# - identifies itself with a descriptive User-Agent
# - waits at least REQUEST_INTERVAL seconds between requests
# - retries throttling/server errors with backoff (honouring Retry-After) and raises after MAX_ATTEMPTS,
#   so a blocked run fails instead of writing incomplete data
class WikiClient
  BASE_URL = 'https://harrypotter.fandom.com'
  API_URL = URI("#{BASE_URL}/api.php")
  USER_AGENT = 'Scrabby/1.0 (+https://github.com/danielschuster-muc/scrabby; data updater for Potter DB)'
  REQUEST_INTERVAL = Float(ENV.fetch('SCRABBY_REQUEST_INTERVAL', '1.0'))
  MAX_ATTEMPTS = Integer(ENV.fetch('SCRABBY_MAX_ATTEMPTS', '6'))
  MAX_BACKOFF = 300
  RETRYABLE_STATUS = [403, 408, 429, 500, 502, 503, 504].freeze
  NETWORK_ERRORS = [SocketError, Timeout::Error, Errno::ECONNRESET, Errno::ECONNREFUSED, Errno::EHOSTUNREACH,
                    EOFError, OpenSSL::SSL::SSLError].freeze

  class Error < StandardError; end

  class << self
    # Parsed HTML of a wiki page, given its https://harrypotter.fandom.com/wiki/... URL.
    # The page content is wrapped with an <h1 id="firstHeading"> holding the display title, like the
    # rendered wiki page, so existing selectors keep working.
    def page_html(url)
      data = api(action: 'parse', page: title_from_url(url), prop: 'text|displaytitle', redirects: 1)
      parse = data.fetch('parse')
      %(<html><body><h1 id="firstHeading">#{parse['displaytitle']}</h1>#{parse['text']}</body></html>)
    end

    # Wiki URLs (as /wiki/... links on the site) of all main-namespace pages in a category.
    def category_member_urls(category)
      urls = []
      params = { action: 'query', list: 'categorymembers', cmtitle: "Category:#{category}", cmnamespace: 0,
                 cmtype: 'page', cmlimit: 'max' }
      loop do
        data = api(**params)
        data.dig('query', 'categorymembers').each { |member| urls << url_for_title(member['title']) }
        break unless data['continue']

        params = params.merge(data['continue'].transform_keys(&:to_sym))
      end
      urls
    end

    def title_from_url(url)
      CGI.unescape(url.delete_prefix("#{BASE_URL}/wiki/")).tr('_', ' ')
    end

    # Same encoding MediaWiki uses for page links (wfUrlencode).
    def url_for_title(title)
      path = URI.encode_www_form_component(title.tr(' ', '_'))
                .gsub('+', '%20')
                .gsub(/%(3B|40|24|21|2A|28|29|2C|2F|7E|3A)/i) { CGI.unescape(Regexp.last_match(0)) }
      "#{BASE_URL}/wiki/#{path}"
    end

    def api(**params)
      uri = API_URL.dup
      uri.query = URI.encode_www_form(params.merge(format: 'json', formatversion: 2))
      data = JSON.parse(get(uri))
      raise Error, "API error for #{params}: #{data['error']}" if data['error']

      data
    end

    private

    def get(uri)
      attempt = 0
      begin
        attempt += 1
        throttle
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 30, read_timeout: 60) do |http|
          http.request(Net::HTTP::Get.new(uri, 'User-Agent' => USER_AGENT, 'Accept' => 'application/json'))
        end
        return response.body.force_encoding(Encoding::UTF_8) if response.is_a?(Net::HTTPSuccess)
        raise Error, "HTTP #{response.code} for #{uri}" unless RETRYABLE_STATUS.include?(response.code.to_i)

        retry_after = response['Retry-After']
        raise Error, "HTTP #{response.code} for #{uri}"
      rescue Error, *NETWORK_ERRORS => e
        raise if e.is_a?(Error) && !e.message.start_with?(*RETRYABLE_STATUS.map { |s| "HTTP #{s}" })
        raise Error, "Giving up after #{attempt} attempts: #{e.message}" if attempt >= MAX_ATTEMPTS

        wait = backoff(attempt, retry_after)
        warn "#{e.message} - retrying in #{wait.round}s (attempt #{attempt}/#{MAX_ATTEMPTS})"
        sleep wait
        retry_after = nil
        retry
      end
    end

    def throttle
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      sleep(@last_request + REQUEST_INTERVAL - now) if @last_request && now < @last_request + REQUEST_INTERVAL
      @last_request = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def backoff(attempt, retry_after)
      seconds = Integer(retry_after, exception: false) if retry_after
      [seconds || ((2**attempt) * 5) + rand(0.0..3.0), MAX_BACKOFF].min
    end
  end
end
