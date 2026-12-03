# frozen_string_literal: true

require 'date'
require 'json'
require 'set'

module AgentSeo
  # Normalises an Ahrefs API response or a user-supplied backlink export (Ahrefs
  # or another tool) into one report: referring-domain count, DR distribution,
  # top referring domains, new and lost domains when dates are present, and a
  # competitor gap (domains that link to competitors but not to the site).
  #
  # The class never sends anything and never reads the network itself. API data
  # comes through an injected client that responds to the AgentSeo::Ahrefs
  # methods; exports come through plain text.
  class BacklinkReport
    DR_BUCKETS = [[0, 19], [20, 39], [40, 59], [60, 79], [80, 100]].freeze
    DEFAULT_TOP = 20
    DEFAULT_WINDOW_DAYS = 30
    DEFAULT_MAX_COMPETITORS = 3

    HEADER_ALIASES = {
      domain: ['domain', 'referring domain', 'referring domains', 'source domain', 'refdomain'],
      url: ['referring page url', 'source url', 'referring url', 'url from', 'page url'],
      dr: ['domain rating', 'dr', 'domain_rating', 'domain rating (dr)', 'domain authority', 'da'],
      backlinks: ['backlinks', 'links to target', 'links', 'dofollow links', 'total backlinks'],
      first_seen: ['first seen', 'first_seen', 'first seen date', 'date first seen'],
      lost: ['lost', 'lost date', 'date lost', 'lost_date', 'lost at']
    }.freeze

    Source = Struct.new(:name, :status, :detail, keyword_init: true) do
      def to_h = { name: name, status: status, detail: detail }
    end

    attr_reader :domain, :sources

    def initialize(domain:, as_of: Date.today, window_days: DEFAULT_WINDOW_DAYS, top: DEFAULT_TOP)
      @domain = self.class.normalize_domain(domain)
      raise ArgumentError, 'domain is required' if @domain.nil? || @domain.empty?

      @as_of = as_of.is_a?(Date) ? as_of : Date.parse(as_of.to_s)
      @window_days = window_days.to_i.positive? ? window_days.to_i : DEFAULT_WINDOW_DAYS
      @top = top.to_i.positive? ? top.to_i : DEFAULT_TOP
      @rows = []
      @competitors = {}
      @domain_rating = nil
      @backlink_stats = nil
      @api_competitor_suggestions = []
      @sources = []
    end

    # ---- Normalisation helpers -------------------------------------------

    def self.normalize_domain(value)
      text = value.to_s.strip.downcase
      return nil if text.empty?

      text = text.sub(%r{\A[a-z][a-z0-9+.-]*://}, '').sub(%r{\A[^@/]*@}, '')
      text = text.split(%r{[/?#]}).first.to_s.sub(/:\d+\z/, '').sub(/\Awww\./, '')
      text.empty? ? nil : text
    end

    # Minimal CSV/TSV parser (stdlib csv is not a default gem on Ruby 3.4+).
    def self.parse_table(text)
      text = decode(text)
      delimiter = sniff_delimiter(text.lines.first.to_s)
      rows = parse_rows(text, delimiter)
      return [] if rows.empty?

      headers = rows.shift.map { |h| h.to_s.strip.downcase }
      rows.reject { |r| r.all? { |c| c.to_s.strip.empty? } }.map do |row|
        headers.each_with_index.to_h { |h, i| [h, row[i].to_s.strip] }
      end
    end

    def self.decode(text)
      raw = text.dup.force_encoding(Encoding::BINARY)
      if raw.start_with?("\xFF\xFE".b)
        raw = raw.byteslice(2..).force_encoding(Encoding::UTF_16LE).encode(Encoding::UTF_8)
      elsif raw.start_with?("\xFE\xFF".b)
        raw = raw.byteslice(2..).force_encoding(Encoding::UTF_16BE).encode(Encoding::UTF_8)
      else
        raw = raw.force_encoding(Encoding::UTF_8)
      end
      raw.delete_prefix("\uFEFF")
    end

    def self.sniff_delimiter(line)
      [",", "\t", ';'].max_by { |d| line.count(d) }
    end

    def self.parse_rows(text, delimiter)
      rows = []
      row = []
      field = +''
      quoted = false
      chars = text.each_char.to_a
      i = 0
      while i < chars.length
        c = chars[i]
        if quoted
          if c == '"' && chars[i + 1] == '"'
            field << '"'
            i += 1
          elsif c == '"'
            quoted = false
          else
            field << c
          end
        elsif c == '"'
          quoted = true
        elsif c == delimiter
          row << field
          field = +''
        elsif c == "\n" || c == "\r"
          i += 1 if c == "\r" && chars[i + 1] == "\n"
          row << field
          rows << row
          row = []
          field = +''
        else
          field << c
        end
        i += 1
      end
      unless field.empty? && row.empty?
        row << field
        rows << row
      end
      rows
    end

    def self.pick(row, key)
      HEADER_ALIASES.fetch(key).each do |alias_name|
        value = row[alias_name]
        return value unless value.nil? || value.empty?
      end
      nil
    end

    def self.parse_date(value)
      return nil if value.nil? || value.strip.empty?

      Date.parse(value.strip)
    rescue ArgumentError, TypeError
      nil
    end

    # ---- Loading data ----------------------------------------------------

    # Load the site's own referring domains from a user-supplied export.
    def load_site_export(text, label: 'site export')
      rows = self.class.parse_table(text)
      @rows.concat(normalize_export_rows(rows))
      note(label, rows.empty? ? 'empty' : 'ok', "#{rows.length} row(s)")
      self
    rescue ArgumentError, EncodingError => e
      note(label, 'error', "could not parse export: #{e.message}")
      self
    end

    # Load a competitor's referring domains from an export. The name defaults to
    # a domain-looking label supplied by the caller.
    def load_competitor_export(name, text)
      key = self.class.normalize_domain(name) || name.to_s
      rows = normalize_export_rows(self.class.parse_table(text))
      @competitors[key] = rows
      note("competitor export #{key}", rows.empty? ? 'empty' : 'ok', "#{rows.length} referring domain(s)")
      self
    rescue ArgumentError, EncodingError => e
      note("competitor export #{name}", 'error', "could not parse export: #{e.message}")
      self
    end

    # Load data through an Ahrefs-compatible client (AgentSeo::Ahrefs or a stub).
    # Each call is isolated: one failing endpoint is labelled, not fatal.
    def load_api(client, competitors: [], limit: 100, max_competitors: DEFAULT_MAX_COMPETITORS)
      fetch('ahrefs domain rating') do
        @domain_rating = extract_domain_rating(client.get_domain_rating(@domain))
      end
      fetch('ahrefs backlinks stats') do
        @backlink_stats = extract_stats(client.get_backlinks_stats(@domain))
      end
      fetch('ahrefs referring domains') do
        rows = extract_list(client.get_referring_domains(@domain, limit: limit), :refdomains, :referring_domains)
        @rows.concat(normalize_api_rows(rows))
        rows.length
      end

      names = Array(competitors).filter_map { |c| self.class.normalize_domain(c) }.uniq
      if names.empty?
        fetch('ahrefs organic competitors') do
          list = extract_list(client.get_organic_competitors(@domain), :competitors)
          @api_competitor_suggestions = list.filter_map { |c| self.class.normalize_domain(value_of(c, :domain)) }
          names = @api_competitor_suggestions.reject { |d| d == @domain }.first(max_competitors)
          names.length
        end
      end
      names.first(max_competitors).each do |name|
        fetch("ahrefs referring domains for #{name}") do
          rows = extract_list(client.get_referring_domains(name, limit: limit), :refdomains, :referring_domains)
          @competitors[name] = normalize_api_rows(rows)
          rows.length
        end
      end
      self
    end

    # ---- Report ----------------------------------------------------------

    def report
      domains = site_domains
      {
        domain: @domain,
        generated_for: @as_of.to_s,
        sources: @sources.map(&:to_h),
        missing_sources: missing_sources,
        domain_rating: @domain_rating,
        backlink_stats: @backlink_stats,
        referring_domain_count: domains.length,
        dr_distribution: dr_distribution(domains),
        top_referring_domains: top_domains(domains),
        new_and_lost: new_and_lost(domains),
        competitor_gap: competitor_gap(domains),
        notes: notes,
        sent: false
      }
    end

    def self.report_lines(result)
      lines = ["Backlink report for #{result[:domain]}"]
      result[:sources].each { |s| lines << "Source: #{s[:name]}: #{s[:status]} (#{s[:detail]})" }
      result[:missing_sources].each { |m| lines << "Missing source: #{m}" }
      lines << "Domain rating: #{result[:domain_rating] || 'unavailable'}"
      lines << "Referring domains: #{result[:referring_domain_count]}"
      lines << 'DR distribution:'
      result[:dr_distribution].each { |bucket, count| lines << "  #{bucket}: #{count}" }
      lines << 'Top referring domains:'
      result[:top_referring_domains].each do |d|
        lines << "  #{d[:domain]} (DR #{d[:dr] || '?'}, #{d[:backlinks] || '?'} links)"
      end
      nl = result[:new_and_lost]
      lines << if nl[:available]
                 "New in last #{nl[:window_days]} days: #{nl[:new].length}; lost: #{nl[:lost].length}"
               else
                 "New and lost: unavailable (#{nl[:reason]})"
               end
      gap = result[:competitor_gap]
      lines << if gap[:available]
                 "Competitor gap: #{gap[:domains].length} domain(s) link to a competitor but not to #{result[:domain]}"
               else
                 "Competitor gap: unavailable (#{gap[:reason]})"
               end
      gap[:domains].first(10).each do |d|
        lines << "  #{d[:domain]} (DR #{d[:dr] || '?'}) links to #{d[:links_to].join(', ')}"
      end
      result[:notes].each { |n| lines << "Note: #{n}" }
      lines << 'Nothing was sent. Outreach output is drafts only.'
      lines
    end

    # Draft-only outreach text. Returns Markdown; the caller decides where to
    # save it. Nothing in this class contacts anyone or looks up contact data.
    def outreach_drafts(result = report, limit: 10)
      targets = result[:competitor_gap][:domains].first(limit)
      lines = ["# Backlink outreach drafts for #{@domain}", '',
               '**DRAFTS ONLY. Nothing has been sent.** Review each draft, find a real contact, ' \
               'and send it yourself only if the link would be genuinely useful to that site\'s readers.', '']
      if targets.empty?
        lines << 'No competitor-gap targets are available, so no drafts were written.'
        return lines.join("\n") << "\n"
      end

      targets.each_with_index do |t, i|
        lines.concat(draft_for(t, i + 1))
      end
      lines.join("\n") << "\n"
    end

    private

    def note(name, status, detail)
      @sources << Source.new(name: name, status: status, detail: detail)
    end

    def fetch(name)
      detail = yield
      note(name, 'ok', detail.is_a?(Integer) ? "#{detail} item(s)" : 'received')
    rescue StandardError => e
      note(name, 'error', redact(e.message))
    end

    def redact(message)
      key = ENV.fetch('AHREFS_API_KEY', '').to_s.strip
      key.empty? ? message.to_s : message.to_s.gsub(key, '[redacted]')
    end

    def notes
      out = []
      out << 'Counts come from the supplied rows; an export or API limit may truncate them.' if @rows.any?
      out << 'Ahrefs API rows do not include first-seen or lost dates, so new and lost needs an export.' if
        @rows.any? && @rows.none? { |r| r[:first_seen] || r[:lost] } && api_used?
      out
    end

    def api_used?
      @sources.any? { |s| s.name.start_with?('ahrefs') && s.status == 'ok' }
    end

    def missing_sources
      missing = []
      missing << 'referring domains (no export and no Ahrefs data)' if @rows.empty?
      missing << 'competitor referring domains (no competitor export or API data)' if @competitors.empty?
      missing << 'domain rating (not provided by an export)' if @domain_rating.nil? && !api_used?
      missing
    end

    def normalize_export_rows(rows)
      rows.filter_map do |row|
        name = self.class.pick(row, :domain) || self.class.pick(row, :url)
        name = self.class.normalize_domain(name)
        next unless name

        {
          domain: name,
          dr: to_number(self.class.pick(row, :dr)),
          backlinks: to_number(self.class.pick(row, :backlinks)),
          first_seen: self.class.parse_date(self.class.pick(row, :first_seen)),
          lost: self.class.parse_date(self.class.pick(row, :lost))
        }
      end
    end

    def normalize_api_rows(rows)
      rows.filter_map do |row|
        name = self.class.normalize_domain(value_of(row, :domain))
        next unless name

        { domain: name, dr: to_number(value_of(row, :domain_rating)),
          backlinks: to_number(value_of(row, :backlinks)), first_seen: nil, lost: nil }
      end
    end

    def to_number(value)
      return value if value.is_a?(Numeric)
      return nil if value.nil?

      text = value.to_s.delete(',').strip
      return nil unless text.match?(/\A-?\d+(\.\d+)?\z/)

      text.include?('.') ? text.to_f : text.to_i
    end

    def value_of(hash, key)
      return nil unless hash.respond_to?(:key?)

      hash[key] || hash[key.to_s]
    end

    def extract_list(response, *keys)
      return response if response.is_a?(Array)
      return [] unless response.respond_to?(:key?)

      keys.each do |k|
        found = value_of(response, k)
        return found if found.is_a?(Array)
      end
      first_array = response.values.find { |v| v.is_a?(Array) }
      first_array || []
    end

    def extract_domain_rating(response)
      value = value_of(response, :domain_rating)
      value = value_of(value, :domain_rating) if value.respond_to?(:key?)
      to_number(value)
    end

    def extract_stats(response)
      stats = value_of(response, :metrics) || response
      return nil unless stats.respond_to?(:key?)

      stats.to_h { |k, v| [k.to_sym, v] }
    end

    # Unique domains for the site, using the highest DR and summed link counts.
    def site_domains
      merge_rows(@rows)
    end

    def merge_rows(rows)
      rows.group_by { |r| r[:domain] }.map do |name, group|
        {
          domain: name,
          dr: group.filter_map { |r| r[:dr] }.max,
          backlinks: group.filter_map { |r| r[:backlinks] }.then { |v| v.empty? ? nil : v.sum },
          first_seen: group.filter_map { |r| r[:first_seen] }.min,
          lost: group.map { |r| r[:lost] }.all? ? group.filter_map { |r| r[:lost] }.max : nil
        }
      end
    end

    def dr_distribution(domains)
      dist = DR_BUCKETS.to_h { |lo, hi| ["#{lo}-#{hi}", 0] }
      dist['unknown'] = 0
      domains.each do |d|
        if d[:dr].nil? || d[:dr] < 0 || d[:dr] > 100
          dist['unknown'] += 1
          next
        end
        score = d[:dr].floor
        bucket = DR_BUCKETS.find { |lo, hi| score >= lo && score <= hi }
        dist[bucket ? "#{bucket[0]}-#{bucket[1]}" : 'unknown'] += 1
      end
      dist
    end

    def top_domains(domains)
      domains.reject { |d| d[:lost] }.sort_by { |d| [-(d[:dr] || -1), -(d[:backlinks] || 0), d[:domain]] }
             .first(@top).map { |d| { domain: d[:domain], dr: d[:dr], backlinks: d[:backlinks] } }
    end

    def new_and_lost(domains)
      return { available: false, reason: 'no first-seen or lost dates in the data' } if
        domains.none? { |d| d[:first_seen] || d[:lost] }

      since = @as_of - @window_days
      {
        available: true,
        window_days: @window_days,
        new: domains.select { |d| d[:first_seen] && d[:first_seen] > since && d[:first_seen] <= @as_of }
                    .map { |d| { domain: d[:domain], dr: d[:dr], first_seen: d[:first_seen].to_s } },
        lost: domains.select { |d| d[:lost] && d[:lost] > since && d[:lost] <= @as_of }
                     .map { |d| { domain: d[:domain], dr: d[:dr], lost: d[:lost].to_s } }
      }
    end

    def competitor_gap(domains)
      return { available: false, reason: 'no competitor data', domains: [] } if @competitors.empty?
      return { available: false, reason: 'no referring domains for the site', domains: [] } if domains.empty?

      mine = domains.reject { |d| d[:lost] }.map { |d| d[:domain] }.to_set
      candidates = Hash.new { |h, k| h[k] = { domain: k, dr: nil, links_to: [] } }
      @competitors.each do |name, rows|
        merge_rows(rows).each do |d|
          next if d[:lost] || mine.include?(d[:domain]) || d[:domain] == @domain || d[:domain] == name

          entry = candidates[d[:domain]]
          entry[:dr] = [entry[:dr], d[:dr]].compact.max
          entry[:links_to] << name
        end
      end
      list = candidates.values.sort_by { |d| [-d[:links_to].length, -(d[:dr] || -1), d[:domain]] }
      { available: true, competitors: @competitors.keys, domains: list }
    end

    def draft_for(target, number)
      competitors = target[:links_to].join(', ')
      [
        "## Draft #{number}: #{target[:domain]}",
        '',
        "- Why this site: it links to #{competitors} and not to #{@domain}#{target[:dr] ? " (DR #{target[:dr]})" : ''}.",
        '- Contact: [find the right editor or owner; do not guess an address]',
        '- Status: DRAFT, NOT SENT',
        '',
        'Subject: [specific subject that names the page you would suggest]',
        '',
        'Hi [name],',
        '',
        "I saw that [page on #{target[:domain]}] links to #{competitors}. " \
        "We published [page on #{@domain}] that covers [specific gap or addition: new data, a tool, a correction]. " \
        'If it would help your readers, you might consider adding it. ' \
        'Either way, thanks for the useful resource.',
        '',
        '[sender name]',
        ''
      ]
    end
  end
end
