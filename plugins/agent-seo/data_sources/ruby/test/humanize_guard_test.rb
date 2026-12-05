# frozen_string_literal: true

require_relative 'test_helper'

class HumanizeGuardTest < Minitest::Test
  def setup
    @guard = AgentSeo::HumanizeGuard.new
  end

  def test_clean_verbatim_splice_with_surgical_fix_passes
    original = <<~MD
      ---
      title: UK Business Account Fees
      ---

      Transfer payouts arrive in 3 to 7 days with a 20% VAT charge on £15 monthly fees.
      Check [official pricing](https://example.com/pricing) before applying.

      | Plan | Price |
      | --- | --- |
      | Starter | £15 |
    MD

    raw_stealthgpt = <<~MD
      Payouts normally land within 3, 7 days, and the £15 monthly fee carries a 20% VAT charge.
      Take a look at [official pricing](https://example.com/pricing) before you apply.
    MD

    final = <<~MD
      ---
      title: UK Business Account Fees
      ---

      Payouts normally land within 3 to 7 days, and the £15 monthly fee carries a 20% VAT charge.
      Take a look at [official pricing](https://example.com/pricing) before you apply.

      | Plan | Price |
      | --- | --- |
      | Starter | £15 |
    MD

    result = @guard.check(original: original, raw: raw_stealthgpt, final: final)
    assert_equal 'ok', result[:status]
    assert_equal false, result[:facts_changed]
    assert_empty result[:range_comma_tells]
    assert_equal false, result[:overlap][:exceeds_rewrite_threshold]
    assert_operator result[:overlap][:rewrite_ratio], :<, 0.10
    assert_empty result[:warnings]
  end

  def test_warns_when_numbers_currencies_signs_or_urls_drift_from_original
    original = 'Plans start at £29 with -5% change and £29 setup. See https://example.com/fees.'
    final = 'Plans start at $29 with 5% change. See https://example.com/other.'

    result = @guard.check(original: original, final: final)
    assert_equal 'warn', result[:status]
    assert_equal true, result[:facts_changed]
    assert_equal ['£29', '£29', '-5%'], result[:facts][:missing_numbers]
    assert_equal ['$29', '5%'], result[:facts][:added_numbers]
    assert_equal ['https://example.com/fees'], result[:facts][:missing_urls]
    assert_equal ['https://example.com/other'], result[:facts][:added_urls]
    assert result[:warnings].any? { |w| w.include?('Original facts changed') }
  end

  def test_normalizes_thousands_commas_and_curly_quotes_without_false_positives
    original = 'Revenue hit £1,000 and the guide says "do not advise" on a 24" screen.'
    final = 'Revenue hit £1000 and the guide says “do not advise” on a 24" monitor.'

    result = @guard.check(original: original, final: final)
    assert_equal 'ok', result[:status]
    assert_equal false, result[:facts_changed]
    assert_equal false, result[:facts][:quotes_changed]
  end

  def test_detects_changed_quotations_with_exact_diff
    original = 'The regulator stated "capital requirements apply immediately".'
    final = 'The regulator stated "capital requirements apply next quarter".'

    result = @guard.check(original: original, final: final)
    assert_equal 'warn', result[:status]
    assert_equal true, result[:facts][:quotes_changed]
    assert_equal ['"capital requirements apply immediately"'], result[:facts][:missing_quotes]
    assert_equal ['"capital requirements apply next quarter"'], result[:facts][:added_quotes]

    report = AgentSeo::HumanizeGuard.report_lines(result).join("\n")
    assert_includes report, 'Quotations changed: yes'
    assert_includes report, 'Missing quotes:'
    assert_includes report, 'Added quotes:'
  end

  def test_range_comma_tells_match_percentages_decimals_hyphens_and_currencies
    original = 'Save 10% to 20%, clear in 1.5 to 2.5 hours, 3 to 7-day window, £10 to £20.'
    final = 'Save 10, 20%, clear in 1.5, 2.5 hours, 3, 7-day window, £10, £20.'

    result = @guard.check(original: original, final: final)
    assert_equal 'warn', result[:status]
    assert_equal ['10, 20%', '1.5, 2.5 hours', '3, 7-day', '£10, £20'], result[:range_comma_tells]
  end

  def test_range_comma_ignores_dates_lists_labels_and_code_fences
    text = <<~MD
      In 2024, 5 days after launch, sales rose.
      On May 12, 2024, 3 months later, volume doubled.
      Pick 1, 2, 3 days off or £10, £20, £30 tiers.
      For tier 2, 10 hours are included.

      ~~~text
      3, 7 days and 10, 20%
      ~~~

      ````markdown
      ```text
      3, 7 days
      ```
      ````
    MD

    result = @guard.check(original: text, final: text)
    assert_equal 'ok', result[:status]
    assert_empty result[:range_comma_tells]
  end

  def test_warns_when_editor_rewrites_more_than_20_percent_of_stealthgpt_phrasing
    original = 'Small businesses compare payment fees, settlement speeds, and monthly pricing before switching.'
    raw = 'Smaller firms usually check transaction charges, payout timelines, and recurring monthly costs ahead of moving providers.'
    final = 'Companies evaluate processing tariffs, transfer intervals, and subscription rates prior to changing vendors.'

    result = @guard.check(original: original, raw: raw, final: final)
    assert_equal 'warn', result[:status]
    assert_equal true, result[:overlap][:exceeds_rewrite_threshold]
    assert_operator result[:overlap][:rewrite_ratio], :>, 0.20
    assert result[:warnings].any? { |w| w.include?('avoid LLM smoothing') }
  end

  def test_exact_rewrite_threshold_boundary_does_not_false_warn_due_to_float_drift
    raw = 'one two three four five six seven eight nine ten'
    final = 'one two three four five six seven alpha beta gamma'

    result = @guard.check(original: raw, raw: raw, final: final, max_rewrite_ratio: 0.3)
    assert_equal false, result[:overlap][:exceeds_rewrite_threshold]
    assert_in_delta 0.3, result[:overlap][:rewrite_ratio]
    assert_equal 'ok', result[:status]
  end

  def test_warns_on_large_added_llm_prose_even_when_raw_is_retained
    raw = 'Payment fees stay simple across standard business transfers.'
    final = "#{raw} Furthermore, organizations should evaluate numerous strategic enterprise considerations when optimizing financial operations across international markets and multi-currency treasury stacks."

    result = @guard.check(original: raw, raw: raw, final: final)
    assert_equal 'warn', result[:status]
    assert_equal false, result[:overlap][:exceeds_rewrite_threshold]
    assert_equal true, result[:overlap][:exceeds_drift_threshold]
    assert result[:warnings].any? { |w| w.include?('check for added LLM prose') }
  end

  def test_unicode_prose_and_curly_apostrophes_are_tokenized_accurately
    raw_ru = 'Малый бизнес сравнивает комиссии и сроки переводов перед сменой банка.'
    final_ru = 'Крупные корпорации оценивают тарифы за обслуживание в новых финансовых системах.'
    ru_result = @guard.check(original: raw_ru, raw: raw_ru, final: final_ru)
    assert_equal 'warn', ru_result[:status]
    assert_operator ru_result[:overlap][:raw_token_count], :>=, 8
    assert_equal true, ru_result[:overlap][:exceeds_rewrite_threshold]

    raw_en = "Don't worry it's fine at the café."
    final_en = 'Don’t worry it’s fine at the café.'
    en_result = @guard.check(original: raw_en, raw: raw_en, final: final_en)
    assert_equal 'ok', en_result[:status]
    assert_in_delta 0.0, en_result[:overlap][:rewrite_ratio]
  end

  def test_empty_raw_file_emits_explicit_warning
    result = @guard.check(original: 'Hello world.', raw: "```ruby\nputs 1\n```\n", final: 'Different prose.')
    assert_equal 'warn', result[:status]
    assert_equal true, result[:overlap][:raw_empty]
    assert result[:warnings].any? { |w| w.include?('contains no prose tokens') }
    report = AgentSeo::HumanizeGuard.report_lines(result).join("\n")
    assert_includes report, 'n/a (raw file contains no prose tokens)'
  end

  def test_crlf_tables_bom_empty_frontmatter_and_html_are_stripped
    original = "\uFEFF---\r\n---\r\nFees stay at 1.5%.\r\n\r\n<div class=\"box\">Note</div>\r\n\r\n| Tier | Rate |\r\n| --- | --- |\r\n| Pro | 1.5% |\r\n"
    raw = 'Fees stay at 1.5% across every payout. Note'
    final = "\uFEFF---\r\n---\r\nFees stay at 1.5% across every payout.\r\n\r\n<div class=\"box\">Note</div>\r\n\r\n| Tier | Rate |\r\n| --- | --- |\r\n| Pro | 1.5% |\r\n"

    result = @guard.check(original: original, raw: raw, final: final)
    assert_equal 'ok', result[:status]
    assert_in_delta 1.0, result[:overlap][:raw_retention_ratio]
    assert_in_delta 0.0, result[:overlap][:rewrite_ratio]
  end

  def test_rejects_invalid_max_rewrite_ratio_in_ruby_api
    assert_raises(ArgumentError) { @guard.check(original: 'a', final: 'a', max_rewrite_ratio: Float::NAN) }
    assert_raises(ArgumentError) { @guard.check(original: 'a', final: 'a', max_rewrite_ratio: -0.1) }
    assert_raises(ArgumentError) { @guard.check(original: 'a', final: 'a', max_rewrite_ratio: 1.5) }
  end
end
