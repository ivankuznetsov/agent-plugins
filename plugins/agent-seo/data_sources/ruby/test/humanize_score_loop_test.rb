# frozen_string_literal: true

require_relative 'test_helper'

# Detector double returning scripted scores per text.
class ScriptedDetector
  attr_reader :seen

  def initialize(scores, configured: true)
    @scores = scores
    @configured = configured
    @seen = []
  end

  def configured?
    @configured
  end

  def detect(text)
    @seen << text
    return { status: 'no_detector_configured', message: 'no detector configured', score: nil } unless @configured

    score = @scores.fetch(text) { raise "no scripted score for #{text.inspect}" }
    { status: 'ok', detector: 'stub', score: score, fraction_ai: score }
  end
end

class HumanizeScoreLoopTest < Minitest::Test
  def loop_for(scores, **options)
    detector = ScriptedDetector.new(scores)
    [AgentSeo::HumanizeScoreLoop.new(detector: detector, **options), detector]
  end

  def test_does_nothing_without_a_detector
    detector = ScriptedDetector.new({}, configured: false)
    result = AgentSeo::HumanizeScoreLoop.new(detector: detector).run('text') { raise 'must not rewrite' }

    assert_equal 'no_detector_configured', result[:status]
    assert_equal 'text', result[:text]
    assert_empty result[:rounds]
    assert_includes result[:warning], 'not proof'
  end

  def test_runs_up_to_three_rounds_and_reports_before_and_after
    scores = { 'v0 ref 12' => 0.9, 'v1 ref 12' => 0.6, 'v2 ref 12' => 0.3, 'v3 ref 12' => 0.1 }
    loop, = loop_for(scores)
    calls = 0
    result = loop.run('v0 ref 12') { |_text, _prev, round| calls += 1; "v#{round} ref 12" }

    assert_equal 3, calls
    assert_equal 'max_rounds', result[:stopped_reason]
    assert_in_delta 0.9, result[:before][:score]
    assert_in_delta 0.1, result[:after][:score]
    assert_equal 'v3 ref 12', result[:text]
    assert_equal %w[accepted accepted accepted], result[:rounds].map { |row| row[:outcome] }
  end

  def test_never_exceeds_three_rounds_even_if_asked
    scores = (0..9).to_h { |i| ["t#{i}", 1.0 - (i * 0.1)] }
    loop, = loop_for(scores, max_rounds: 10)
    count = 0
    loop.run('t0') { |_t, _p, round| count += 1; "t#{round}" }
    assert_equal 3, count
  end

  def test_stops_early_and_keeps_best_when_score_stops_improving
    scores = { 'a 1' => 0.8, 'b 1' => 0.5, 'c 1' => 0.55 }
    loop, = loop_for(scores)
    calls = 0
    result = loop.run('a 1') { |_t, _p, round| calls += 1; %w[b c d][round - 1] + ' 1' }

    assert_equal 2, calls
    assert_equal 'no_improvement', result[:stopped_reason]
    assert_equal 'b 1', result[:text]
    assert_in_delta 0.5, result[:after][:score]
    assert_equal %w[accepted no_improvement], result[:rounds].map { |row| row[:outcome] }
  end

  def test_rejects_a_round_that_changes_facts_and_keeps_prior_text
    original = 'Revenue rose 12% in 2024, see https://example.com/report.'
    scores = { original => 0.9 }
    loop, detector = loop_for(scores)
    result = loop.run(original) { |_t, _p, _round| 'Revenue rose 15% in 2024, see https://example.com/report.' }

    assert_equal 'facts_changed', result[:stopped_reason]
    assert_equal original, result[:text]
    assert_equal [original], detector.seen
    assert_equal ['rejected_facts_changed'], result[:rounds].map { |row| row[:outcome] }
  end

  def test_reports_detector_errors_without_raising
    detector = Object.new
    def detector.configured? = true

    def detector.detect(_text)
      @calls = (@calls || 0) + 1
      return { status: 'ok', score: 0.7 } if @calls == 1

      { status: 'error', message: 'boom', score: nil }
    end
    result = AgentSeo::HumanizeScoreLoop.new(detector: detector).run('x') { 'y' }
    assert_equal 'detector_error', result[:stopped_reason]
    assert_equal 'x', result[:text]
  end

  def test_short_circuits_when_initial_score_already_at_floor
    loop, detector = loop_for({ 'already human' => 0.005 })
    result = loop.run('already human') { raise 'must not rewrite' }
    assert_equal 'ok', result[:status]
    assert_equal 'score_floor', result[:stopped_reason]
    assert_empty result[:rounds]
    assert_equal ['already human'], detector.seen
  end
end
