# frozen_string_literal: true

require 'json'
require 'net/http'
require 'open3'
require 'shellwords'
require 'uri'

module AgentSeo
  # Optional AI-text detector scoring. Scores are indicative, not proof.
  #
  # Backends, in order:
  # 1. Pangram, when PANGRAM_API_KEY is set (async task API, model pangram-4).
  # 2. A local command hook named by SEO_DETECT_COMMAND (for example a wrapper
  #    around Binoculars, Fast-DetectGPT, or the OpenAI RoBERTa detector). The
  #    command reads text on stdin and prints JSON with a fraction_ai (or
  #    score) number between 0 and 1.
  # 3. Otherwise nothing is called and the result is "no detector configured".
  #
  # detect never raises for missing configuration or transport errors; it
  # returns a result hash with a status. HTTP and process execution are
  # injectable so tests need no network.
  class AiDetector
    PANGRAM_BASE_URL = 'https://text.external-api.pangram.com'
    PANGRAM_MODEL = 'pangram-4'
    WARNING = 'Detector scores are indicative, not proof of how a text was written.'
    NO_DETECTOR = 'no detector configured'

    # Default HTTP client: callable(method, url, headers:, body:) -> [status, body].
    class NetHttp
      def call(method, url, headers: {}, body: nil)
        uri = URI.parse(url)
        raise ArgumentError, 'detector URLs must use https' unless uri.scheme == 'https'

        request_class = method == :post ? Net::HTTP::Post : Net::HTTP::Get
        request = request_class.new(uri.request_uri, headers)
        request.body = body if body
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 30) do |http|
          http.request(request)
        end
        [response.code.to_i, response.body.to_s]
      end
    end

    # Default command runner: callable(argv, stdin) -> [stdout, stderr, success?].
    class CommandRunner
      def call(argv, stdin)
        stdout, stderr, status = Open3.capture3([argv.first, argv.first], *argv[1..], stdin_data: stdin)
        [stdout, stderr, status.success?]
      end
    end

    attr_reader :poll_interval, :max_polls

    def initialize(env: ENV, http: NetHttp.new, runner: CommandRunner.new,
                   sleeper: ->(seconds) { sleep(seconds) }, poll_interval: 1.0, max_polls: 60)
      @env = env
      @http = http
      @runner = runner
      @sleeper = sleeper
      @poll_interval = poll_interval
      @max_polls = max_polls
    end

    def configured?
      !backend.nil?
    end

    # @return [Symbol, nil] :pangram, :local_command, or nil
    def backend
      return :pangram if present?(@env['PANGRAM_API_KEY'])
      return :local_command if present?(@env['SEO_DETECT_COMMAND'])

      nil
    end

    def detect(text)
      case backend
      when :pangram then detect_pangram(text)
      when :local_command then detect_local(text)
      else not_configured
      end
    rescue StandardError => e
      error_result(backend, "#{e.class}: #{redact(e.message)}")
    end

    def self.report_lines(result)
      lines = ['AI-text detector (indicative only, not proof):']
      case result[:status]
      when 'ok'
        lines << "  - Detector: #{result[:detector]}"
        lines << "  - Prediction: #{result[:prediction_short]}" if result[:prediction_short]
        %i[fraction_ai fraction_ai_assisted fraction_human].each do |key|
          lines << "  - #{key}: #{result[key]}" unless result[key].nil?
        end
        lines << "  - Score (lower is more human-like): #{result[:score]}"
      when 'no_detector_configured'
        lines << "  - #{NO_DETECTOR}"
        lines << '  - Set PANGRAM_API_KEY, or set SEO_DETECT_COMMAND to a local detector command.'
      else
        lines << "  - Detector error: #{result[:message]}"
      end
      lines << "  - #{WARNING}"
      lines
    end

    private

    def present?(value)
      !value.nil? && !value.to_s.strip.empty?
    end

    def not_configured
      { status: 'no_detector_configured', detector: nil, message: NO_DETECTOR, score: nil, warning: WARNING }
    end

    def error_result(detector, message)
      { status: 'error', detector: detector&.to_s, message: message, score: nil, warning: WARNING }
    end

    def redact(message)
      key = @env['PANGRAM_API_KEY'].to_s.strip
      key.empty? ? message : message.gsub(key, '[redacted]')
    end

    def detect_pangram(text)
      key = @env['PANGRAM_API_KEY'].to_s.strip
      headers = { 'x-api-key' => key, 'Content-Type' => 'application/json' }
      payload = JSON.generate(text: text, model: PANGRAM_MODEL)
      status, body = @http.call(:post, "#{PANGRAM_BASE_URL}/task", headers: headers, body: payload)
      return error_result(:pangram, "task submit failed with HTTP #{status}") unless status.between?(200, 299)

      task_id = JSON.parse(body)['task_id']
      return error_result(:pangram, 'task submit returned no task_id') if task_id.to_s.empty?

      poll_pangram(task_id, headers)
    end

    def poll_pangram(task_id, headers)
      @max_polls.times do |attempt|
        status, body = @http.call(:get, "#{PANGRAM_BASE_URL}/task/#{URI.encode_www_form_component(task_id)}",
                                  headers: headers.reject { |name, _| name == 'Content-Type' })
        return error_result(:pangram, "task poll failed with HTTP #{status}") unless status.between?(200, 299)

        data = JSON.parse(body)
        case data['stage']
        when 'STAGE_SUCCESS' then return pangram_result(data)
        when 'STAGE_FAILED' then return error_result(:pangram, 'detector task failed')
        end
        @sleeper.call(@poll_interval) if attempt < @max_polls - 1
      end
      error_result(:pangram, "task did not finish after #{@max_polls} polls")
    end

    def pangram_result(data)
      fraction_ai = data['fraction_ai']
      return error_result(:pangram, 'detector response has no numeric fraction_ai') unless fraction_ai.is_a?(Numeric)

      {
        status: 'ok',
        detector: 'pangram',
        model: PANGRAM_MODEL,
        version: data['version'],
        prediction_short: data['prediction_short'],
        fraction_ai: fraction_ai,
        fraction_ai_assisted: data['fraction_ai_assisted'],
        fraction_human: data['fraction_human'],
        score: fraction_ai,
        warning: WARNING
      }
    end

    def detect_local(text)
      argv = Shellwords.split(@env['SEO_DETECT_COMMAND'].to_s)
      return error_result(:local_command, 'SEO_DETECT_COMMAND is empty') if argv.empty?

      stdout, stderr, success = @runner.call(argv, text)
      return error_result(:local_command, "command failed: #{stderr.to_s.strip[0, 200]}") unless success

      data = JSON.parse(stdout)
      score = data['fraction_ai'] || data['score']
      return error_result(:local_command, 'command output has no fraction_ai or score') unless score.is_a?(Numeric)

      {
        status: 'ok',
        detector: 'local_command',
        prediction_short: data['prediction_short'],
        fraction_ai: score,
        fraction_ai_assisted: data['fraction_ai_assisted'],
        fraction_human: data['fraction_human'],
        score: score,
        warning: WARNING
      }
    end
  end
end
