# frozen_string_literal: true

module AgentSeo
  # Score loop for humanize: up to three revision rounds, scored by an
  # AiDetector. Only runs when a detector is configured. A round is accepted
  # only when it lowers the score and keeps URLs, numbers, and quoted strings
  # unchanged. The loop stops early when a round does not improve the score.
  # Scores are indicative, not proof.
  class HumanizeScoreLoop
    MAX_ROUNDS = 3
    MIN_IMPROVEMENT = 0.01

    def initialize(detector:, max_rounds: MAX_ROUNDS)
      @detector = detector
      @max_rounds = [[max_rounds.to_i, 1].max, MAX_ROUNDS].min
    end

    # @yield [text, previous_result, round] returns revised text
    def run(text, &rewriter)
      return skipped('no_detector_configured', text, @detector.detect(text)) unless @detector.configured?
      raise ArgumentError, 'a rewriter block is required' unless rewriter

      before = @detector.detect(text)
      return skipped(before[:status], text, before) unless before[:status] == 'ok'

      best_text = text
      best = before
      rounds = []
      stopped = 'max_rounds'

      if best[:score] <= MIN_IMPROVEMENT
        return {
          status: 'ok',
          before: before,
          after: best,
          text: best_text,
          rounds: rounds,
          stopped_reason: 'score_floor',
          warning: AiDetector::WARNING
        }
      end

      @max_rounds.times do |index|
        revised = rewriter.call(best_text, best, index + 1)
        if AiMarkerDetector.damage?(text, revised)
          rounds << round_row(index + 1, nil, 'rejected_facts_changed')
          stopped = 'facts_changed'
          break
        end

        result = @detector.detect(revised)
        unless result[:status] == 'ok'
          rounds << round_row(index + 1, nil, 'detector_error')
          stopped = 'detector_error'
          break
        end

        if best[:score] - result[:score] >= MIN_IMPROVEMENT
          rounds << round_row(index + 1, result[:score], 'accepted')
          best_text = revised
          best = result
          if best[:score] <= MIN_IMPROVEMENT
            stopped = 'score_floor'
            break
          end
        else
          rounds << round_row(index + 1, result[:score], 'no_improvement')
          stopped = 'no_improvement'
          break
        end
      end

      {
        status: 'ok',
        before: before,
        after: best,
        text: best_text,
        rounds: rounds,
        stopped_reason: stopped,
        warning: AiDetector::WARNING
      }
    end

    private

    def round_row(number, score, outcome)
      { round: number, score: score, outcome: outcome }
    end

    def skipped(status, text, detection)
      {
        status: status,
        before: detection,
        after: nil,
        text: text,
        rounds: [],
        stopped_reason: status,
        message: status == 'no_detector_configured' ? AiDetector::NO_DETECTOR : detection[:message],
        warning: AiDetector::WARNING
      }
    end
  end
end
