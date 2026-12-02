# frozen_string_literal: true

require_relative 'test_helper'

class AiMarkerBenchmarkTest < Minitest::Test
  def test_benchmark_meets_quality_floors
    result = AgentSeo::AiMarkerBenchmark.run
    assert_equal 0, result[:false_positives], result[:rows].inspect
    assert_equal 0, result[:false_negatives], result[:rows].inspect
    assert_in_delta 1.0, result[:precision]
    assert_in_delta 1.0, result[:recall]
    assert_in_delta 0.0, result[:false_positive_rate]
    assert_in_delta 0.0, result[:damage_rate]
  end

  def test_clean_rewrite_does_not_change_facts_on_fixtures
    dir = AgentSeo::AiMarkerBenchmark.default_fixture_dir
    manifest = JSON.parse(File.read(File.join(dir, 'manifest.json')))
    manifest['files'].each do |entry|
      path = File.join(dir, entry['path'])
      original = File.read(path, encoding: 'UTF-8')
      cleaned = AgentSeo::ContentScrubber.clean_content(original)
      refute AgentSeo::AiMarkerDetector.damage?(original, cleaned), entry['path']
    end
  end
end
