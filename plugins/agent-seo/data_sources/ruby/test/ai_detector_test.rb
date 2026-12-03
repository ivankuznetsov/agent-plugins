# frozen_string_literal: true

require_relative 'test_helper'

# Stub HTTP client that records calls and replays canned responses.
class StubHttp
  attr_reader :calls

  def initialize(responses)
    @responses = responses
    @calls = []
  end

  def call(method, url, headers: {}, body: nil)
    @calls << { method: method, url: url, headers: headers, body: body }
    @responses.shift || raise('unexpected extra HTTP call')
  end
end

class AiDetectorTest < Minitest::Test
  SUCCESS = {
    'stage' => 'STAGE_SUCCESS', 'version' => '4.0', 'prediction_short' => 'Mixed',
    'fraction_ai' => 0.4, 'fraction_ai_assisted' => 0.1, 'fraction_human' => 0.5
  }.freeze

  def detector(env, http: StubHttp.new([]), runner: nil, **options)
    args = { env: env, http: http, sleeper: ->(_seconds) {} }.merge(options)
    args[:runner] = runner if runner
    AgentSeo::AiDetector.new(**args)
  end

  def test_no_detector_configured_makes_no_calls_and_does_not_fail
    http = StubHttp.new([])
    runner = ->(*) { raise 'must not run a command' }
    result = detector({}, http: http, runner: runner).detect('some text')

    assert_equal 'no_detector_configured', result[:status]
    assert_equal 'no detector configured', result[:message]
    assert_nil result[:score]
    assert_empty http.calls
    assert_includes result[:warning], 'not proof'
  end

  def test_blank_key_counts_as_not_configured
    http = StubHttp.new([])
    assert_equal 'no_detector_configured', detector({ 'PANGRAM_API_KEY' => '  ' }, http: http).detect('x')[:status]
    assert_empty http.calls
  end

  def test_pangram_submits_task_then_polls_until_success
    http = StubHttp.new([
                          [200, JSON.generate('task_id' => 'abc-123')],
                          [200, JSON.generate('stage' => 'STAGE_PENDING')],
                          [200, JSON.generate(SUCCESS)]
                        ])
    result = detector({ 'PANGRAM_API_KEY' => 'test-key-not-real' }, http: http).detect('Hello world')

    submit, poll1, poll2 = http.calls
    assert_equal :post, submit[:method]
    assert_equal 'https://text.external-api.pangram.com/task', submit[:url]
    assert_equal 'test-key-not-real', submit[:headers]['x-api-key']
    assert_equal({ 'text' => 'Hello world', 'model' => 'pangram-4' }, JSON.parse(submit[:body]))
    assert_equal :get, poll1[:method]
    assert_equal 'https://text.external-api.pangram.com/task/abc-123', poll1[:url]
    assert_equal 'test-key-not-real', poll2[:headers]['x-api-key']

    assert_equal 'ok', result[:status]
    assert_equal 'pangram', result[:detector]
    assert_equal 'Mixed', result[:prediction_short]
    assert_in_delta 0.4, result[:fraction_ai]
    assert_in_delta 0.1, result[:fraction_ai_assisted]
    assert_in_delta 0.5, result[:fraction_human]
    assert_in_delta 0.4, result[:score]
    refute_includes result.to_s, 'test-key-not-real'
  end

  def test_pangram_failed_stage_is_an_error_result_not_an_exception
    http = StubHttp.new([[200, JSON.generate('task_id' => 't')], [200, JSON.generate('stage' => 'STAGE_FAILED')]])
    result = detector({ 'PANGRAM_API_KEY' => 'k' }, http: http).detect('x')
    assert_equal 'error', result[:status]
    assert_nil result[:score]
  end

  def test_pangram_http_error_is_reported_without_the_key
    http = StubHttp.new([[401, '{"error":"bad key secret-key-value"}']])
    result = detector({ 'PANGRAM_API_KEY' => 'secret-key-value' }, http: http).detect('x')
    assert_equal 'error', result[:status]
    refute_includes result.to_s, 'secret-key-value'
  end

  def test_pangram_transport_exception_is_redacted
    http = ->(*_args, **_kwargs) { raise 'connect failed for secret-key-value' }
    result = detector({ 'PANGRAM_API_KEY' => 'secret-key-value' }, http: http).detect('x')
    assert_equal 'error', result[:status]
    refute_includes result.to_s, 'secret-key-value'
  end

  def test_pangram_polling_gives_up_after_max_polls
    pending = [200, JSON.generate('stage' => 'STAGE_PENDING')]
    http = StubHttp.new([[200, JSON.generate('task_id' => 't')], pending, pending])
    result = detector({ 'PANGRAM_API_KEY' => 'k' }, http: http, max_polls: 2).detect('x')
    assert_equal 'error', result[:status]
    assert_includes result[:message], 'did not finish'
  end

  def test_local_command_hook_is_used_without_network
    http = StubHttp.new([])
    seen = []
    runner = lambda do |argv, stdin|
      seen << [argv, stdin]
      [JSON.generate('fraction_ai' => 0.25), '', true]
    end
    result = detector({ 'SEO_DETECT_COMMAND' => 'my-detector --fast "two words"' }, http: http, runner: runner).detect('abc')

    assert_equal [[['my-detector', '--fast', 'two words'], 'abc']], seen
    assert_equal 'ok', result[:status]
    assert_equal 'local_command', result[:detector]
    assert_in_delta 0.25, result[:score]
    assert_empty http.calls
  end

  def test_local_command_accepts_score_key_and_reports_bad_output
    ok = ->(*) { [JSON.generate('score' => 0.9), '', true] }
    assert_in_delta 0.9, detector({ 'SEO_DETECT_COMMAND' => 'd' }, runner: ok).detect('x')[:score]

    bad = ->(*) { ['not json', '', true] }
    assert_equal 'error', detector({ 'SEO_DETECT_COMMAND' => 'd' }, runner: bad).detect('x')[:status]

    failing = ->(*) { ['', 'boom', false] }
    assert_equal 'error', detector({ 'SEO_DETECT_COMMAND' => 'd' }, runner: failing).detect('x')[:status]
  end

  def test_pangram_takes_priority_over_local_command
    http = StubHttp.new([[200, JSON.generate('task_id' => 't')], [200, JSON.generate(SUCCESS)]])
    runner = ->(*) { raise 'must not run' }
    env = { 'PANGRAM_API_KEY' => 'k', 'SEO_DETECT_COMMAND' => 'd' }
    assert_equal 'pangram', detector(env, http: http, runner: runner).detect('x')[:detector]
  end

  def test_report_lines_always_warn_and_name_missing_configuration
    lines = AgentSeo::AiDetector.report_lines(detector({}).detect('x')).join("\n")
    assert_includes lines, 'no detector configured'
    assert_includes lines, 'not proof'
  end

  def test_default_http_client_refuses_non_https
    assert_raises(ArgumentError) { AgentSeo::AiDetector::NetHttp.new.call(:get, 'http://example.com/') }
  end

  def test_pangram_missing_numeric_fraction_ai_is_an_error
    bad = { 'stage' => 'STAGE_SUCCESS', 'prediction_short' => 'Mixed' }
    http = StubHttp.new([[200, JSON.generate('task_id' => 't')], [200, JSON.generate(bad)]])
    result = detector({ 'PANGRAM_API_KEY' => 'k' }, http: http).detect('x')
    assert_equal 'error', result[:status]
    assert_nil result[:score]
  end

  def test_whitespace_padded_key_is_still_redacted
    http = ->(*_args, **_kwargs) { raise 'auth error for secret-key-value' }
    result = detector({ 'PANGRAM_API_KEY' => "  secret-key-value\n" }, http: http).detect('x')
    assert_equal 'error', result[:status]
    refute_includes result.to_s, 'secret-key-value'
  end

  def test_command_runner_does_not_invoke_shell_for_single_quoted_token
    result = AgentSeo::AiDetector.new(env: { 'SEO_DETECT_COMMAND' => "'echo pwned; true'" }).detect('x')
    assert_equal 'error', result[:status]
  end
end
