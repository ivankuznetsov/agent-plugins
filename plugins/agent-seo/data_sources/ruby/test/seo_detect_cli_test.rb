# frozen_string_literal: true

require_relative 'test_helper'
require 'open3'
require 'rbconfig'
require 'tmpdir'

class SeoDetectCliTest < Minitest::Test
  CLI = File.expand_path('../bin/seo-detect', __dir__)
  CLEAN_ENV = { 'PANGRAM_API_KEY' => nil, 'SEO_DETECT_COMMAND' => nil }.freeze

  def run_cli(*arguments, env: CLEAN_ENV, stdin_data: '', chdir: nil)
    options = { stdin_data: stdin_data }
    options[:chdir] = chdir if chdir
    Open3.capture3(env, RbConfig.ruby, CLI, *arguments, **options)
  end

  def test_reports_no_detector_configured_and_exits_zero
    stdout, stderr, status = run_cli(stdin_data: 'Some text to score.')

    assert status.success?, stderr
    assert_includes stdout, 'no detector configured'
    assert_includes stdout, 'not proof'
  end

  def test_json_output_has_status_and_warning
    stdout, _stderr, status = run_cli('--json', stdin_data: 'text')
    payload = JSON.parse(stdout)

    assert status.success?
    assert_equal 'no_detector_configured', payload['status']
    assert_includes payload['warning'], 'not proof'
  end

  def test_local_command_hook_scores_a_file
    Dir.mktmpdir('seo-detect') do |dir|
      script = File.join(dir, 'detector.rb')
      File.write(script, "puts '{\"fraction_ai\": 0.42}'\n")
      File.write(File.join(dir, 'a.md'), 'Hello there.')
      env = CLEAN_ENV.merge('SEO_DETECT_COMMAND' => "#{RbConfig.ruby} #{script}")
      stdout, stderr, status = run_cli('--file', 'a.md', '--json', env: env, chdir: dir)
      payload = JSON.parse(stdout)

      assert status.success?, stderr
      assert_equal 'ok', payload['status']
      assert_equal 'local_command', payload['detector']
      assert_in_delta 0.42, payload['score']
    end
  end

  def test_compare_reports_before_after_and_facts_check
    Dir.mktmpdir('seo-detect') do |dir|
      script = File.join(dir, 'detector.rb')
      File.write(script, <<~'RUBY')
        text = STDIN.read
        puts %({"fraction_ai": #{text.include?('tapestry') ? 0.9 : 0.2}})
      RUBY
      File.write(File.join(dir, 'a.md'), 'The tapestry of 12 results.')
      File.write(File.join(dir, 'b.md'), 'The 12 results.')
      File.write(File.join(dir, 'c.md'), 'The 13 results.')
      env = CLEAN_ENV.merge('SEO_DETECT_COMMAND' => "#{RbConfig.ruby} #{script}")

      stdout, stderr, status = run_cli('--compare', 'a.md', 'b.md', '--json', env: env, chdir: dir)
      payload = JSON.parse(stdout)
      assert status.success?, stderr
      assert_in_delta 0.9, payload['before']['score']
      assert_in_delta 0.2, payload['after']['score']
      assert_equal false, payload['facts_changed']

      stdout, = run_cli('--compare', 'a.md', 'c.md', '--json', env: env, chdir: dir)
      assert_equal true, JSON.parse(stdout)['facts_changed']
    end
  end

  def test_rejects_paths_outside_the_working_directory
    Dir.mktmpdir('seo-detect-project') do |project|
      Dir.mktmpdir('seo-detect-outside') do |outside|
        File.write(File.join(outside, 'secret.md'), 'x')
        stdout, stderr, status = run_cli('--file', File.join(outside, 'secret.md'), chdir: project)

        refute status.success?
        assert_empty stdout
        assert_includes stderr, 'outside the working directory'
      end
    end
  end

  def test_compare_surfaces_after_detector_error_in_top_level_status
    Dir.mktmpdir('seo-detect-err') do |dir|
      script = File.join(dir, 'detector.rb')
      File.write(script, <<~'RUBY')
        text = STDIN.read
        if text.include?('fail')
          warn 'detector crashed'
          exit 1
        end
        puts '{"fraction_ai": 0.5}'
      RUBY
      File.write(File.join(dir, 'a.md'), 'Good text.')
      File.write(File.join(dir, 'b.md'), 'Trigger fail text.')
      env = CLEAN_ENV.merge('SEO_DETECT_COMMAND' => "#{RbConfig.ruby} #{script}")

      stdout, stderr, status = run_cli('--compare', 'a.md', 'b.md', '--json', env: env, chdir: dir)
      payload = JSON.parse(stdout)
      assert status.success?, stderr
      assert_equal 'error', payload['status']
      assert_equal 'ok', payload['before']['status']
      assert_equal 'error', payload['after']['status']
    end
  end
end
