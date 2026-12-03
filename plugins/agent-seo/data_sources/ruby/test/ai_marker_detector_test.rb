# frozen_string_literal: true

require_relative 'test_helper'

class AiMarkerDetectorTest < Minitest::Test
  def setup
    @detector = AgentSeo::AiMarkerDetector.new
  end

  def reported_patterns(content)
    @detector.analyze(content)[:reported].map { |finding| finding[:pattern] }
  end

  def gated_reasons(content)
    @detector.analyze(content)[:gated].map { |finding| finding[:gate_reason] }
  end

  def test_does_not_claim_authorship
    result = @detector.analyze('delve into the topic')
    assert_equal false, result[:authorship_claim]
    refute_includes @detector.report_lines(result).join("\n").downcase, 'written by'
    refute_includes @detector.report_lines(result).join("\n").downcase, 'ai-authored'
    refute_includes @detector.report_lines(result).join("\n").downcase, 'authored'
  end

  def test_quotes_the_matched_text
    result = @detector.analyze('Please delve into the logs.')
    finding = result[:reported].find { |item| item[:pattern] == 'ai_vocabulary' }
    assert finding
    assert_includes finding[:quote].downcase, 'delve'
  end

  def test_single_em_dash_in_long_text_is_gated
    body = "The puncture was a glass cut — nothing exotic, just grit.\n\n" + ('A sentence about the repair. ' * 40)
    reasons = gated_reasons(body)
    assert_includes reasons, 'rare_legitimate_use'
    refute_includes reported_patterns(body), 'em_dash_overuse'
  end

  def test_three_em_dashes_are_reported
    body = 'One — two — three — four.'
    assert_includes reported_patterns(body), 'em_dash_overuse'
  end

  def test_quoted_delve_is_a_false_positive_and_is_gated
    body = 'The review said: "Researchers who delve into register allocation often stop."'
    result = @detector.analyze(body)
    assert result[:reported].none? { |finding| finding[:quote].include?('delve') }
    assert result[:gated].any? { |finding| finding[:gate_reason] == 'quoted_or_code' && finding[:quote].downcase.include?('delve') }
  end

  def test_code_fence_chatbot_phrase_is_gated
    body = "Intro text.\n\n```c\n// as an AI would not write this comment\nint n = 42;\n```\n"
    result = @detector.analyze(body)
    assert result[:reported].none? { |finding| finding[:pattern] == 'chatbot_artifact' }
    assert result[:gated].any? { |finding| finding[:gate_reason] == 'quoted_or_code' }
  end

  def test_financial_leverage_is_gated
    body = 'The company used modest leverage: a debt ratio of 0.35 after refinancing.'
    result = @detector.analyze(body)
    assert result[:reported].none? { |finding| finding[:quote].downcase.include?('leverage') }
    assert_includes gated_reasons(body), 'financial_context'
  end

  def test_foster_care_is_gated
    body = 'The council added 14 foster care placements this quarter.'
    result = @detector.analyze(body)
    assert result[:reported].none? { |finding| finding[:quote].downcase.include?('foster') }
    assert_includes gated_reasons(body), 'care_context'
  end

  def test_vague_leverage_is_reported
    body = 'Teams should leverage innovation across every workflow today.'
    assert(@detector.analyze(body)[:reported].any? { |finding| finding[:quote].downcase.include?('leverage') })
  end

  def test_chatbot_opener_is_reported
    body = "Sure! Here's a comprehensive guide. As an AI, I'd be happy to help."
    assert_includes reported_patterns(body), 'chatbot_artifact'
  end

  def test_report_never_says_the_text_is_ai_written
    lines = @detector.report_lines(@detector.analyze('As an AI, I hope this helps you delve into the tapestry of work.'))
    joined = lines.join("\n").downcase
    %w[authored authorship written-by ghostwritten].each { |word| refute_includes joined, word }
  end

  def test_delve_into_and_testament_phrases_are_not_double_counted
    delve = @detector.analyze('Please delve into the logs.')
    assert_equal 1, delve[:reported].length

    testament = @detector.analyze('This stands as a testament to the team.')
    assert_equal 1, testament[:reported].length
  end

  def test_inline_quoted_or_backtick_sparkle_is_gated
    body = "Use `✨` or write \"✨ magic\" when quoting UI text."
    result = @detector.analyze(body)
    assert_empty result[:reported]
    assert result[:gated].any? { |finding| finding[:pattern] == 'decorative_styling' && finding[:gate_reason] == 'quoted_or_code' }
  end

  def test_damage_detects_percent_changes_and_ignores_url_trailing_punctuation
    assert AgentSeo::AiMarkerDetector.damage?('50% of users agreed.', '50 users agreed.')
    assert AgentSeo::AiMarkerDetector.damage?('Revenue hit 1,234,567.', 'Revenue hit 1,234,568.')
    refute AgentSeo::AiMarkerDetector.damage?(
      'See https://example.com/report. More details follow.',
      'See https://example.com/report for more details.'
    )
  end
end
