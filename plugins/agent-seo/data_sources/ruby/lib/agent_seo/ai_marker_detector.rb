# frozen_string_literal: true

module AgentSeo
  # Detects mechanically checkable writing patterns that often appear in
  # generic machine-generated prose. Findings quote the text and name the
  # pattern. They never claim authorship or that a person did or did not write
  # the source.
  #
  # Contextual gates skip matches inside code, blockquotes, and quotation
  # marks, and skip rare or domain-specific uses that are common false
  # positives (a single em dash, "leverage" next to financial terms, and so
  # on).
  class AiMarkerDetector
    CHATBOT_PHRASES = [
      'as an ai',
      'as a language model',
      'i hope this helps',
      'let me know if you',
      "i'd be happy to",
      'sure! here',
      'of course! here'
    ].freeze

    AI_PHRASES = [
      'delve into',
      'delves into',
      'delving into',
      'tapestry of',
      'landscape of',
      "it's important to note",
      'it is important to note',
      "it's worth noting",
      'it should be noted that',
      'in this article, we will',
      "let's dive in",
      'before we dive in',
      "in today's digital",
      "in today's fast-paced",
      "in today's world",
      "in today's age",
      'stands as a testament',
      'a testament to',
      'plays a crucial role',
      'unlock the potential',
      'elevate your',
      'comprehensive guide',
      'whether you\'re a',
      'whether you are a',
      'for beginners and experts alike',
      'navigating the',
      'in the world of',
      'a myriad of',
      'at the end of the day',
      'the future of',
      'only time will tell',
      'in order to fully understand',
      'cutting-edge',
      'realm of',
      'furthermore',
      'moreover'
    ].freeze

    AI_WORDS = %w[
      delve delves delving
      embark embarking
      harness harnessing
    ].freeze

    FINANCIAL_LEVERAGE_CONTEXT = /\b(debt|ratio|capital|financial|finance|equity|loan|interest)\b/i.freeze
    FOSTER_CARE_CONTEXT = /\b(care|child|children|parent|family|homes?)\b/i.freeze

    EM_DASH_MIN_COUNT = 3
    EM_DASH_MIN_DENSITY_WORDS = 150 # flag 2 dashes only in very short text

    SLIPPERY_THRESHOLD = 3 # ungated findings that mark a file as "sloppy" for the benchmark

    Finding = Struct.new(:pattern, :quote, :line, :column, :gated, :gate_reason, keyword_init: true) do
      def to_h
        {
          pattern: pattern,
          quote: quote,
          line: line,
          column: column,
          gated: gated,
          gate_reason: gate_reason
        }
      end
    end

    def analyze(content)
      ignored = ignored_ranges(content)
      findings = []
      findings.concat(scan_phrases(content, ignored, CHATBOT_PHRASES, 'chatbot_artifact'))
      findings.concat(scan_phrases(content, ignored, AI_PHRASES, 'ai_vocabulary'))
      findings.concat(scan_words(content, ignored))
      findings.concat(scan_leverage_and_foster(content, ignored))
      findings.concat(scan_em_dashes(content, ignored))
      findings.concat(scan_decorative(content, ignored))
      {
        findings: findings.map(&:to_h),
        reported: findings.reject(&:gated).map(&:to_h),
        gated: findings.select(&:gated).map(&:to_h),
        sloppy_prediction: findings.count { |finding| !finding.gated } >= SLIPPERY_THRESHOLD ||
          findings.any? { |finding| !finding.gated && finding.pattern == 'chatbot_artifact' },
        authorship_claim: false
      }
    end

    def report_lines(result)
      reported = result[:reported]
      lines = [
        'AI-marker scan (detect only; pattern matches, not a verdict on who wrote the text):',
        "  - Reported matches: #{reported.length}",
        "  - Gated (skipped) matches: #{result[:gated].length}"
      ]
      if reported.empty?
        lines << '  - No unguarded patterns found.'
      else
        reported.each do |finding|
          lines << format(
            '  - [%<pattern>s] line %<line>d, column %<column>d: "%<quote>s"',
            finding
          )
        end
      end
      lines
    end

    def self.extract_facts(content)
      urls = content.scan(%r{https?://[^\s)\]>]+})
      numbers = content.scan(/\b\d+(?:[.,]\d+)?%?\b/)
      quotes = content.scan(/“[^”]+”|"[^"]+"/)
      { urls: urls, numbers: numbers, quotes: quotes }
    end

    def self.damage?(original, rewritten)
      before = extract_facts(original)
      after = extract_facts(rewritten)
      before[:urls] != after[:urls] || before[:numbers] != after[:numbers] ||
        normalize_quotes(before[:quotes]) != normalize_quotes(after[:quotes])
    end

    def self.normalize_quotes(quotes)
      quotes.map { |quote| quote.gsub(/\p{Cf}/, '').gsub(/[[:space:]]*—[[:space:]]*/, ' - ') }
    end

    private

    def ignored_ranges(content)
      ranges = []
      content.scan(/```.*?```/m) { ranges << Regexp.last_match.offset(0) }
      content.scan(/`[^`\n]+`/) { ranges << Regexp.last_match.offset(0) }
      content.scan(/(?:^>.*\n?)+/) { ranges << Regexp.last_match.offset(0) }
      content.scan(/“[^”]*”/) { ranges << Regexp.last_match.offset(0) }
      content.scan(/"([^"\n]{1,400})"/) { ranges << Regexp.last_match.offset(0) }
      ranges
    end

    def ignored?(index, ranges)
      ranges.any? { |start, stop| index >= start && index < stop }
    end

    def scan_phrases(content, ignored, phrases, pattern)
      findings = []
      lower = content.downcase
      phrases.each do |phrase|
        start = 0
        while (index = lower.index(phrase, start))
          quote = snippet(content, index, phrase.length)
          line, column = line_and_column(content, index)
          if ignored?(index, ignored)
            findings << Finding.new(pattern: pattern, quote: quote, line: line, column: column,
                                    gated: true, gate_reason: 'quoted_or_code')
          else
            findings << Finding.new(pattern: pattern, quote: quote, line: line, column: column,
                                    gated: false, gate_reason: nil)
          end
          start = index + phrase.length
        end
      end
      findings
    end

    def scan_words(content, ignored)
      findings = []
      content.scan(/\b(?:delve|delves|delving|embark|embarking|harness|harnessing)\b/i) do
        match = Regexp.last_match
        index = match.begin(0)
        line, column = line_and_column(content, index)
        quote = match[0]
        gated = ignored?(index, ignored)
        findings << Finding.new(pattern: 'ai_vocabulary', quote: quote, line: line, column: column,
                                gated: gated, gate_reason: gated ? 'quoted_or_code' : nil)
      end
      findings
    end

    def scan_leverage_and_foster(content, ignored)
      findings = []
      content.scan(/\b(leverage|leveraging|foster|fostering)\b/i) do
        match = Regexp.last_match
        index = match.begin(0)
        word = match[1]
        line, column = line_and_column(content, index)
        window = context_window(content, index, 80)
        if ignored?(index, ignored)
          reason = 'quoted_or_code'
          gated = true
        elsif word.downcase.start_with?('leverage') && window.match?(FINANCIAL_LEVERAGE_CONTEXT)
          reason = 'financial_context'
          gated = true
        elsif word.downcase.start_with?('foster') && window.match?(FOSTER_CARE_CONTEXT)
          reason = 'care_context'
          gated = true
        else
          reason = nil
          gated = false
        end
        findings << Finding.new(pattern: 'ai_vocabulary', quote: match[0], line: line, column: column,
                                gated: gated, gate_reason: reason)
      end
      findings
    end

    def scan_em_dashes(content, ignored)
      matches = []
      index = 0
      while (hit = content.index('—', index))
        unless ignored?(hit, ignored)
          line, column = line_and_column(content, hit)
          matches << Finding.new(pattern: 'em_dash_overuse', quote: snippet(content, [hit - 24, 0].max, 48),
                                 line: line, column: column, gated: false, gate_reason: nil)
        end
        index = hit + 1
      end
      words = content.split(/\s+/).length
      overuse = matches.length >= EM_DASH_MIN_COUNT ||
                (matches.length >= 2 && words.positive? && (words / matches.length) < EM_DASH_MIN_DENSITY_WORDS)
      if overuse
        matches
      else
        matches.map { |finding| finding.tap { |item| item.gated = true; item.gate_reason = 'rare_legitimate_use' } }
      end
    end

    def scan_decorative(content, ignored)
      findings = []
      content.each_line.with_index(1) do |line, line_number|
        next if line.start_with?('```') || ignored?(offset_for_line(content, line_number), ignored)

        if line.match?(/✨/)
          findings << Finding.new(pattern: 'decorative_styling', quote: line.strip[0, 80],
                                  line: line_number, column: (line.index('✨') || 0) + 1,
                                  gated: false, gate_reason: nil)
        elsif line.match?(/^#+\s+\S.*[😀-🙏✨🔥🚀✅💡]/)
          findings << Finding.new(pattern: 'decorative_styling', quote: line.strip[0, 80],
                                  line: line_number, column: 1, gated: false, gate_reason: nil)
        end
      end
      findings
    end

    def snippet(content, index, length)
      content[index, [length, 80].max].to_s.gsub(/\s+/, ' ').strip[0, 80]
    end

    def line_and_column(content, index)
      before = content[0, index]
      line = before.count("\n") + 1
      column = index - (before.rindex("\n") || -1)
      [line, column]
    end

    def offset_for_line(content, line_number)
      return 0 if line_number <= 1

      parts = content.split("\n", -1)
      parts[0, line_number - 1].join("\n").length + 1
    end

    def context_window(content, index, radius)
      start = [index - radius, 0].max
      content[start, radius * 2].to_s
    end
  end
end
