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

  def test_warns_when_numbers_or_urls_drift_from_original
    original = 'Plans start at £29 with 20% VAT. See https://example.com/fees.'
    final = 'Plans start at £39 with 20% VAT. See https://example.com/other.'

    result = @guard.check(original: original, final: final)
    assert_equal 'warn', result[:status]
    assert_equal true, result[:facts_changed]
    assert_equal ['29'], result[:facts][:missing_numbers]
    assert_equal ['39'], result[:facts][:added_numbers]
    assert_equal ['https://example.com/fees'], result[:facts][:missing_urls]
    assert_equal ['https://example.com/other'], result[:facts][:added_urls]
    assert result[:warnings].any? { |w| w.include?('Original facts changed') }
  end

  def test_warns_when_stealthgpt_range_comma_remains
    original = 'Payouts clear in 3 to 7 days.'
    final = 'Payouts clear in 3, 7 days.'

    result = @guard.check(original: original, final: final)
    assert_equal 'warn', result[:status]
    assert_equal ['3, 7 days'], result[:range_comma_tells]
    assert result[:warnings].any? { |w| w.include?('range-comma') }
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

  def test_untouched_tables_and_code_in_final_do_not_trigger_rewrite_warning
    original = "Fees stay at 1.5%.\n\n```bash\necho 1.5%\n```\n\n| Tier | Rate |\n| --- | --- |\n| Pro | 1.5% |\n"
    raw = 'Fees stay at 1.5% across every standard payout.'
    final = "Fees stay at 1.5% across every standard payout.\n\n```bash\necho 1.5%\n```\n\n| Tier | Rate |\n| --- | --- |\n| Pro | 1.5% |\n"

    result = @guard.check(original: original, raw: raw, final: final)
    assert_equal 'ok', result[:status]
    assert_in_delta 1.0, result[:overlap][:raw_retention_ratio]
    assert_in_delta 0.0, result[:overlap][:rewrite_ratio]
  end
end
