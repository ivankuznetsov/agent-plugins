# frozen_string_literal: true

module AgentSeo
  # Compares a final humanized file against:
  # 1. Original numbers, URLs, and quotations (to catch fact drift),
  # 2. Common StealthGPT range-comma tells (e.g. "3, 7 days"), and
  # 3. Raw StealthGPT output token overlap (warns if >20% of StealthGPT's
  #    phrasing was rewritten by an editor agent).
  class HumanizeGuard
    DEFAULT_MAX_REWRITE_RATIO = 0.20

    RANGE_COMMA_REGEX = /\b\d+,\s+\d+\s+(?:business\s+days?|working\s+days?|days?|weeks?|months?|years?|hours?|minutes?|seconds?|%|percent)\b/i

    def check(original:, final:, raw: nil, max_rewrite_ratio: DEFAULT_MAX_REWRITE_RATIO)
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
      lines << '    - Quotations changed: yes' if facts[:quotes_changed]

      unless result[:range_comma_tells].empty?
        lines << "  - Range-comma tells found: #{result[:range_comma_tells].join('; ')}"
      end

      if (overlap = result[:overlap])
        retained_pct = format('%.1f%%', overlap[:raw_retention_ratio] * 100)
        rewritten_pct = format('%.1f%%', overlap[:rewrite_ratio] * 100)
        dice_pct = format('%.1f%%', overlap[:token_overlap_ratio] * 100)
        lines << "  - Raw StealthGPT token retention: #{retained_pct} (rewritten: #{rewritten_pct}, dice overlap: #{dice_pct})"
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

    def compare_facts(original, final)
      before = AiMarkerDetector.extract_facts(original)
      after = AiMarkerDetector.extract_facts(final)

      missing_numbers, added_numbers = multiset_diff(before[:numbers], after[:numbers])
      missing_urls, added_urls = multiset_diff(before[:urls], after[:urls])

      before_quotes = AiMarkerDetector.normalize_quotes(before[:quotes]).sort
      after_quotes = AiMarkerDetector.normalize_quotes(after[:quotes]).sort
      quotes_changed = before_quotes != after_quotes

      facts_changed = !missing_numbers.empty? || !added_numbers.empty? ||
                      !missing_urls.empty? || !added_urls.empty? || quotes_changed

      {
        facts_changed: facts_changed,
        missing_numbers: missing_numbers,
        added_numbers: added_numbers,
        missing_urls: missing_urls,
        added_urls: added_urls,
        quotes_changed: quotes_changed
      }
    end

    def find_range_commas(content)
      cleaned = content.gsub(/```.*?```/m, ' ').gsub(/`[^`\n]+`/, ' ')
      cleaned.scan(RANGE_COMMA_REGEX).uniq
    end

    def compare_overlap(raw, final, max_rewrite_ratio)
      raw_tokens = tokenize_prose(raw)
      final_tokens = tokenize_prose(final)

      raw_counts = raw_tokens.tally
      final_counts = final_tokens.tally

      shared = raw_counts.sum { |token, count| [count, final_counts.fetch(token, 0)].min }
      raw_total = raw_tokens.length
      final_total = final_tokens.length

      retention = raw_total.positive? ? (shared.to_f / raw_total) : 1.0
      dice = (raw_total + final_total).positive? ? ((2.0 * shared) / (raw_total + final_total)) : 1.0
      rewrite_ratio = 1.0 - retention
      exceeded = raw_total.positive? && rewrite_ratio > max_rewrite_ratio

      {
        raw_token_count: raw_total,
        final_token_count: final_total,
        shared_token_count: shared,
        raw_retention_ratio: retention.round(4),
        token_overlap_ratio: dice.round(4),
        rewrite_ratio: rewrite_ratio.round(4),
        max_rewrite_ratio: max_rewrite_ratio,
        exceeds_rewrite_threshold: exceeded
      }
    end

    def tokenize_prose(content)
      text = content.dup
      text.sub!(/\A---\r?\n.*?\r?\n---\r?\n?/m, ' ')
      text.gsub!(/```.*?```/m, ' ')
      text.gsub!(/^[ \t]*\|.*\|[ \t]*$/, ' ')
      text.gsub!(/!\[([^\]]*)\]\([^)]+\)/, '\1')
      text.gsub!(/\[([^\]]+)\]\([^)]+\)/, '\1')
      text.gsub!(/`[^`\n]+`/, ' ')
      text.downcase.scan(/[a-z0-9]+(?:['’][a-z0-9]+)*/)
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

      if overlap && overlap[:exceeds_rewrite_threshold]
        pct = format('%.1f%%', overlap[:rewrite_ratio] * 100)
        limit = format('%.0f%%', max_rewrite_ratio * 100)
        warnings << "Final text rewrote #{pct} of raw StealthGPT phrasing (threshold: #{limit}); avoid LLM smoothing."
      end

      warnings
    end
  end
end
