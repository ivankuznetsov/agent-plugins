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
      vocab_spans = []
      vocab_spans.concat(scan_phrases_with_spans(content, ignored, AI_PHRASES, 'ai_vocabulary'))
      vocab_spans.concat(scan_words_with_spans(content, ignored))
      findings.concat(deduplicate_spans(vocab_spans))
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
      urls = content.scan(%r{https?://[^\s)\]>]+}).map { |url| url.sub(/[.,;:!?"']+$/, '') }
      numbers = content.scan(/\b\d+(?:[.,]\d+)*(?:%|\b)/)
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
      quotes.map do |quote|
        quote.gsub(/\p{Cf}/, '')
             .gsub(/[ \t]*—[ \t]*(?=\r?\n|\z)/, ' -')
             .gsub(/[ \t]*—[ \t]*/, ' - ')
      end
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
      deduplicate_spans(scan_phrases_with_spans(content, ignored, phrases, pattern))
    end

    def scan_phrases_with_spans(content, ignored, phrases, pattern)
      spans = []
      phrases.each do |phrase|
        regex = /(?<!\w)#{Regexp.escape(phrase)}(?!\w)/i
        content.scan(regex) do
          match = Regexp.last_match
          index = match.begin(0)
          stop = match.end(0)
          quote = snippet(content, index, stop - index)
          line, column = line_and_column(content, index)
          gated = ignored?(index, ignored)
          finding = Finding.new(pattern: pattern, quote: quote, line: line, column: column,
                                gated: gated, gate_reason: gated ? 'quoted_or_code' : nil)
          spans << [index, stop, finding]
        end
      end
      spans
    end

    def scan_words_with_spans(content, ignored)
      spans = []
      content.scan(/\b(?:#{AI_WORDS.join('|')})\b/i) do
        match = Regexp.last_match
        index = match.begin(0)
        stop = match.end(0)
        line, column = line_and_column(content, index)
        quote = match[0]
        gated = ignored?(index, ignored)
        finding = Finding.new(pattern: 'ai_vocabulary', quote: quote, line: line, column: column,
                              gated: gated, gate_reason: gated ? 'quoted_or_code' : nil)
        spans << [index, stop, finding]
      end
      spans
    end

    def deduplicate_spans(spans)
      kept = []
      spans.sort_by { |start, stop, _| [start, -(stop - start)] }.each do |start, stop, finding|
        next if kept.any? { |k_start, k_stop, _| start < k_stop && stop > k_start }

        kept << [start, stop, finding]
      end
      kept.map { |_, _, finding| finding }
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
      line_offset = 0
      content.each_line.with_index(1) do |line, line_number|
        unless line.start_with?('```') || ignored?(line_offset, ignored)
          if (sparkle_col = line.index('✨'))
            gated = ignored?(line_offset + sparkle_col, ignored)
            findings << Finding.new(pattern: 'decorative_styling', quote: line.strip[0, 80],
                                    line: line_number, column: sparkle_col + 1,
                                    gated: gated, gate_reason: gated ? 'quoted_or_code' : nil)
          elsif (emoji_match = line.match(/^#+\s+\S.*?([😀-🙏✨🔥🚀✅💡])/))
            emoji_col = emoji_match.begin(1)
            gated = ignored?(line_offset + emoji_col, ignored)
            findings << Finding.new(pattern: 'decorative_styling', quote: line.strip[0, 80],
                                    line: line_number, column: emoji_col + 1,
                                    gated: gated, gate_reason: gated ? 'quoted_or_code' : nil)
          end
        end
        line_offset += line.length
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

    def context_window(content, index, radius)
      start = [index - radius, 0].max
      content[start, radius * 2].to_s
    end
  end
end
