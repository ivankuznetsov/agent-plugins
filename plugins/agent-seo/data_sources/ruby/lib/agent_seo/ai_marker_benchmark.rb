# frozen_string_literal: true

require 'json'

module AgentSeo
  # Runs the detect-only marker scan and the formatting cleaner against a
  # labeled fixture set. Reports precision, recall, false-positive rate, and
  # the share of files whose facts (URLs, numbers, quoted strings) changed
  # after a clean rewrite.
  class AiMarkerBenchmark
    def self.default_fixture_dir
      File.expand_path('../../test/fixtures/ai_markers', __dir__)
    end

    def self.run(fixture_dir = default_fixture_dir)
      manifest = JSON.parse(File.read(File.join(fixture_dir, 'manifest.json')))
      detector = AiMarkerDetector.new
      rows = manifest.fetch('files').map do |entry|
        path = File.join(fixture_dir, entry.fetch('path'))
        content = File.read(path, encoding: 'UTF-8')
        result = detector.analyze(content)
        cleaned = ContentScrubber.clean_content(content)
        {
          path: entry['path'],
          label: entry['label'],
          predicted: result[:sloppy_prediction] ? 'sloppy' : 'human',
          reported: result[:reported].length,
          damaged: AiMarkerDetector.damage?(content, cleaned)
        }
      end
      metrics(rows).merge(rows: rows)
    end

    def self.metrics(rows)
      labels = rows.group_by { |row| [row[:label], row[:predicted]] }
      count = lambda { |label, predicted| (labels[[label, predicted]] || []).length }
      tp = count.call('sloppy', 'sloppy')
      fp = count.call('human', 'sloppy')
      tn = count.call('human', 'human')
      fn = count.call('sloppy', 'human')
      predicted_positive = tp + fp
      actual_positive = tp + fn
      actual_negative = tn + fp
      precision = predicted_positive.zero? ? 1.0 : tp.to_f / predicted_positive
      recall = actual_positive.zero? ? 1.0 : tp.to_f / actual_positive
      fpr = actual_negative.zero? ? 0.0 : fp.to_f / actual_negative
      damage_rate = rows.empty? ? 0.0 : rows.count { |row| row[:damaged] }.to_f / rows.length
      {
        true_positives: tp,
        false_positives: fp,
        true_negatives: tn,
        false_negatives: fn,
        precision: precision,
        recall: recall,
        false_positive_rate: fpr,
        damage_rate: damage_rate
      }
    end
  end
end
