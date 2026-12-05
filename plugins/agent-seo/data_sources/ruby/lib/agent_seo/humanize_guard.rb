# frozen_string_literal: true

module AgentSeo
  # Compares a final humanized file against:
  # 1. Original numbers (including currency symbols/signs), URLs, and quotations,
  # 2. Common StealthGPT range-comma tells (e.g. "3, 7 days", "10, 20%", "£10, £20"), and
  # 3. Raw StealthGPT output token overlap (warns if >20% of StealthGPT's
  #    phrasing was rewritten or diluted by added LLM prose).
  class HumanizeGuard
    DEFAULT_MAX_REWRITE_RATIO = 0.20

    SIGNED_NUMBER_REGEX = /(?<![\p{L}\p{N}])(?:-?[£$€¥]|[£$€¥]-?|-)?\d+(?:[.,]\d+)*(?:%|(?![\p{L}\p{N}]))/
    THOUSANDS_NUMBER_REGEX = /\A(-?[£$€¥]?)(\d{1,3}(?:,\d{3})+)(\.\d+)?(%?)\z/
    QUOTED_SPAN_REGEX = /(?<![\p{N}])"([^"\r\n]{1,400})"/

    UNIT_RANGE_COMMA_REGEX = /
      (?<!\d,\s)(?<!\d,)
      \b(\d+(?:\.\d+)?),\s+(\d+(?:\.\d+)?)
      (?:
        \s*(%)(?![\p{L}\p{N}])
        |
        [\s-]+(business\s+days?|working\s+days?|days?|weeks?|months?|years?|hours?|minutes?|seconds?|percent)\b
      )
    /ix

    CURRENCY_RANGE_COMMA_REGEX = /
      (?<!\d,\s)(?<!\d,)
      ([£$€¥])(\d+(?:\.\d+)?),\s+\1(\d+(?:\.\d+)?)(?![\p{L}\p{N}])
    /x

    LABEL_BEFORE_NUMBER_REGEX = /\b(?:tier|plan|step|level|part|phase|stage|option|item|chapter|section|version|grade|class|page|line|row|no\.?)\s+\z/i

    def check(original:, final:, raw: nil, max_rewrite_ratio: DEFAULT_MAX_REWRITE_RATIO)
      validate_ratio!(max_rewrite_ratio)

      facts = compare_facts(original, final)
      range_commas = find_range_commas(final)
      overlap = raw.nil? ? nil : compare_overlap(raw, final, max_rewrite_ratio)

      warnings = build_warnings(facts, range_commas, overlap, max_rewrite_ratio)

      {
        status: warnings.empty? ? 'ok' : 'warn',
        facts_changed: facts[:facts_changed],
        facts: facts,
        range_comma_tells: range_commas,
        overlap: overlap,
        warnings: warnings
      }
    end

    def self.report_lines(result)
      lines = ["Humanize guard status: #{result[:status]}"]
      facts = result[:facts]
      lines << "  - Original numbers/URLs/quotes intact: #{facts[:facts_changed] ? 'no' : 'yes'}"
      lines << "    - Missing numbers: #{facts[:missing_numbers].join(', ')}" unless facts[:missing_numbers].empty?
      lines << "    - Added numbers: #{facts[:added_numbers].join(', ')}" unless facts[:added_numbers].empty?
      lines << "    - Missing URLs: #{facts[:missing_urls].join(', ')}" unless facts[:missing_urls].empty?
      lines << "    - Added URLs: #{facts[:added_urls].join(', ')}" unless facts[:added_urls].empty?
      if facts[:quotes_changed]
        lines << '    - Quotations changed: yes'
        lines << "      - Missing quotes: #{facts[:missing_quotes].join('; ')}" unless facts[:missing_quotes].empty?
        lines << "      - Added quotes: #{facts[:added_quotes].join('; ')}" unless facts[:added_quotes].empty?
      end

      unless result[:range_comma_tells].empty?
        lines << "  - Range-comma tells found: #{result[:range_comma_tells].join('; ')}"
      end

      if (overlap = result[:overlap])
        if overlap[:raw_empty]
          lines << '  - Raw StealthGPT token retention: n/a (raw file contains no prose tokens)'
        else
          retained_pct = format('%.1f%%', overlap[:raw_retention_ratio] * 100)
          rewritten_pct = format('%.1f%%', overlap[:rewrite_ratio] * 100)
          dice_pct = format('%.1f%%', overlap[:token_overlap_ratio] * 100)
          lines << "  - Raw StealthGPT token retention: #{retained_pct} (rewritten: #{rewritten_pct}, dice overlap: #{dice_pct})"
        end
      end

      if result[:warnings].empty?
        lines << '  - Warnings: none'
      else
        lines << '  - Warnings:'
        result[:warnings].each { |warning| lines << "    - #{warning}" }
      end

      lines
    end

    private

    def validate_ratio!(ratio)
      return if ratio.is_a?(Numeric) && ratio.respond_to?(:finite?) && ratio.finite? && (0.0..1.0).cover?(ratio)
      return if ratio.is_a?(Integer) && (0..1).cover?(ratio)

      raise ArgumentError, "max_rewrite_ratio must be a finite number between 0.0 and 1.0 (got #{ratio.inspect})"
    end

    def compare_facts(original, final)
      before = extract_facts(original)
      after = extract_facts(final)

      missing_numbers, added_numbers = multiset_diff(before[:numbers], after[:numbers])
      missing_urls, added_urls = multiset_diff(before[:urls], after[:urls])
      missing_quotes, added_quotes = multiset_diff(before[:quotes], after[:quotes])
      quotes_changed = !missing_quotes.empty? || !added_quotes.empty?

      facts_changed = !missing_numbers.empty? || !added_numbers.empty? ||
                      !missing_urls.empty? || !added_urls.empty? || quotes_changed

      {
        facts_changed: facts_changed,
        missing_numbers: missing_numbers,
        added_numbers: added_numbers,
        missing_urls: missing_urls,
        added_urls: added_urls,
        quotes_changed: quotes_changed,
        missing_quotes: missing_quotes,
        added_quotes: added_quotes
      }
    end

    def extract_facts(content)
      normalized = normalize_newlines(content)
      urls = normalized.scan(%r{https?://[^\s)\]>]+}).map { |url| url.sub(/[.,;:!?"']+$/, '') }
      numbers = normalized.scan(SIGNED_NUMBER_REGEX).map { |num| normalize_number(num) }

      quote_source = normalized.gsub(/[“”]/, '"')
      raw_quotes = quote_source.scan(QUOTED_SPAN_REGEX).map { |match| "\"#{match[0]}\"" }
      quotes = AiMarkerDetector.normalize_quotes(raw_quotes)

      { urls: urls, numbers: numbers, quotes: quotes }
    end

    def normalize_number(token)
      compact = token.gsub(/\A([£$€¥])\s+/, '\1')
      return compact unless (match = THOUSANDS_NUMBER_REGEX.match(compact))

      "#{match[1]}#{match[2].delete(',')}#{match[3]}#{match[4]}"
    end

    def find_range_commas(content)
      cleaned = strip_code(normalize_newlines(content))
      matches = []

      cleaned.scan(UNIT_RANGE_COMMA_REGEX) do
        match = Regexp.last_match
        first_num = match[1].to_f
        second_num = match[2].to_f
        next unless first_num < second_num

        prefix = cleaned[[match.begin(0) - 32, 0].max...match.begin(0)]
        next if prefix.match?(LABEL_BEFORE_NUMBER_REGEX)

        matches << match[0]
      end

      cleaned.scan(CURRENCY_RANGE_COMMA_REGEX) do
        match = Regexp.last_match
        first_num = match[2].to_f
        second_num = match[3].to_f
        next unless first_num < second_num

        prefix = cleaned[[match.begin(0) - 32, 0].max...match.begin(0)]
        next if prefix.match?(/(?:[£$€¥]\d+(?:\.\d+)?,\s*)\z/)

        suffix = cleaned[match.end(0), 24]
        next if suffix.match?(/\A,\s*[£$€¥]\d/)

        matches << match[0]
      end

      matches.uniq
    end

    def compare_overlap(raw, final, max_rewrite_ratio)
      raw_tokens = tokenize_prose(raw)
      final_tokens = tokenize_prose(final)

      raw_total = raw_tokens.length
      final_total = final_tokens.length

      if raw_total.zero?
        return {
          raw_empty: true,
          raw_token_count: 0,
          final_token_count: final_total,
          shared_token_count: 0,
          raw_retention_ratio: 0.0,
          token_overlap_ratio: 0.0,
          rewrite_ratio: 1.0,
          dice_drift_ratio: 1.0,
          max_rewrite_ratio: max_rewrite_ratio,
          exceeds_rewrite_threshold: false,
          exceeds_drift_threshold: false
        }
      end

      raw_counts = raw_tokens.tally
      final_counts = final_tokens.tally
      shared = raw_counts.sum { |token, count| [count, final_counts.fetch(token, 0)].min }

      limit_r = Rational(max_rewrite_ratio.to_s)
      retention_r = Rational(shared, raw_total)
      rewrite_r = Rational(raw_total - shared, raw_total)
      dice_r = Rational(2 * shared, raw_total + final_total)
      dice_drift_r = Rational(raw_total + final_total - (2 * shared), raw_total + final_total)

      exceeds_rewrite = rewrite_r > limit_r
      exceeds_drift = dice_drift_r > limit_r

      {
        raw_empty: false,
        raw_token_count: raw_total,
        final_token_count: final_total,
        shared_token_count: shared,
        raw_retention_ratio: retention_r.to_f.round(4),
        token_overlap_ratio: dice_r.to_f.round(4),
        rewrite_ratio: rewrite_r.to_f.round(4),
        dice_drift_ratio: dice_drift_r.to_f.round(4),
        max_rewrite_ratio: max_rewrite_ratio,
        exceeds_rewrite_threshold: exceeds_rewrite,
        exceeds_drift_threshold: exceeds_drift
      }
    end

    def normalize_newlines(content)
      content.delete_prefix("\uFEFF").gsub("\r\n", "\n").gsub("\r", "\n")
    end

    def strip_fenced_code(text)
      # Strip matching backtick or tilde fenced blocks (3+ markers), then any unclosed fence.
      stripped = text.gsub(/^[ \t]*(`{3,}|~{3,})[^\n]*\n.*?(?:\n[ \t]*\1[ \t]*(?=\n|\z)|\z)/m, ' ')
      stripped.gsub(/^[ \t]*(`{3,}|~{3,})[^\n]*\n[ \t]*\1[ \t]*(?=\n|\z)/, ' ')
    end

    def strip_code(text)
      strip_fenced_code(text).gsub(/`[^`\n]+`/, ' ')
    end

    def tokenize_prose(content)
      text = normalize_newlines(content)
      text.sub!(/\A---\n(?:.*?\n)?---(?:\n|\z)/m, ' ')
      text = strip_fenced_code(text)
      text.gsub!(/^[ \t]*\|.*\|[ \t]*$/, ' ')
      text.gsub!(/<!--.*?-->/m, ' ')
      text.gsub!(%r{</?[a-zA-Z][^>]*>}, ' ')
      text.gsub!(/!\[([^\]]*)\]\([^)]+\)/, '\1')
      text.gsub!(/\[([^\]]+)\]\([^)]+\)/, '\1')
      text.gsub!(/`[^`\n]+`/, ' ')
      text.tr!('’‘', "''")
      text.downcase.scan(/[\p{L}\p{N}]+(?:'[\p{L}\p{N}]+)*/)
    end

    def multiset_diff(before, after)
      before_counts = before.tally
      after_counts = after.tally
      missing = []
      added = []

      before_counts.each do |item, count|
        delta = count - after_counts.fetch(item, 0)
        delta.times { missing << item } if delta.positive?
      end

      after_counts.each do |item, count|
        delta = count - before_counts.fetch(item, 0)
        delta.times { added << item } if delta.positive?
      end

      [missing, added]
    end

    def format_percent(ratio)
      pct = (ratio * 100).round(1)
      pct == pct.to_i ? "#{pct.to_i}%" : format('%.1f%%', pct)
    end

    def build_warnings(facts, range_commas, overlap, max_rewrite_ratio)
      warnings = []
      if facts[:facts_changed]
        parts = []
        parts << "missing numbers: #{facts[:missing_numbers].join(', ')}" unless facts[:missing_numbers].empty?
        parts << "added numbers: #{facts[:added_numbers].join(', ')}" unless facts[:added_numbers].empty?
        parts << "missing URLs: #{facts[:missing_urls].join(', ')}" unless facts[:missing_urls].empty?
        parts << "added URLs: #{facts[:added_urls].join(', ')}" unless facts[:added_urls].empty?
        parts << 'quotations changed' if facts[:quotes_changed]
        warnings << "Original facts changed (#{parts.join('; ')})."
      end

      unless range_commas.empty?
        warnings << "Possible StealthGPT range-comma tell(s) remaining: #{range_commas.join(', ')}."
      end

      if overlap
        limit = format_percent(max_rewrite_ratio)
        if overlap[:raw_empty]
          warnings << 'Raw StealthGPT file contains no prose tokens; phrasing retention could not be verified.'
        elsif overlap[:exceeds_rewrite_threshold]
          pct = format('%.1f%%', overlap[:rewrite_ratio] * 100)
          warnings << "Final text rewrote #{pct} of raw StealthGPT phrasing (threshold: #{limit}); avoid LLM smoothing."
        elsif overlap[:exceeds_drift_threshold]
          pct = format('%.1f%%', overlap[:dice_drift_ratio] * 100)
          warnings << "Final text drifted #{pct} from raw StealthGPT output (threshold: #{limit}); check for added LLM prose."
        end
      end

      warnings
    end
  end
end
