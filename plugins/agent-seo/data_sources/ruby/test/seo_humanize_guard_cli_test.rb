# frozen_string_literal: true

require_relative 'test_helper'
require 'open3'
require 'rbconfig'
require 'tmpdir'

class SeoHumanizeGuardCliTest < Minitest::Test
  CLI = File.expand_path('../bin/seo-humanize-guard', __dir__)
  WRAPPER = File.expand_path('../../../scripts/humanize-guard.sh', __dir__)

  def run_cli(*arguments, chdir: nil)
    options = {}
    options[:chdir] = chdir if chdir
    Open3.capture3(RbConfig.ruby, CLI, *arguments, **options)
  end

  def test_json_output_reports_clean_and_warn_states
    Dir.mktmpdir('seo-humanize-guard') do |dir|
      File.write(File.join(dir, 'orig.md'), 'Fees are £10 per month at https://example.com/a.')
      File.write(File.join(dir, 'raw.md'), 'Monthly fees stay at £10 over at https://example.com/a.')
      File.write(File.join(dir, 'final.md'), 'Monthly fees stay at £10 over at https://example.com/a.')
      File.write(File.join(dir, 'drifted.md'), 'Subscription charges total £15 every cycle via https://example.com/b.')

      stdout, stderr, status = run_cli('--original', 'orig.md', '--raw', 'raw.md', '--final', 'final.md', '--json', chdir: dir)
      assert status.success?, stderr
      payload = JSON.parse(stdout)
      assert_equal 'ok', payload['status']
      assert_equal false, payload['facts_changed']
      assert_equal false, payload['overlap']['exceeds_rewrite_threshold']

      stdout, stderr, status = run_cli('--original', 'orig.md', '--raw', 'raw.md', '--final', 'drifted.md', '--strict', '--json', chdir: dir)
      refute status.success?
      assert_empty stderr
      payload = JSON.parse(stdout)
      assert_equal 'warn', payload['status']
      assert_equal true, payload['facts_changed']
      assert_equal true, payload['overlap']['exceeds_rewrite_threshold']
    end
  end

  def test_wrapper_script_runs_guard
    Dir.mktmpdir('seo-humanize-guard-wrap') do |dir|
      File.write(File.join(dir, 'orig.md'), 'Clear in 3 to 7 days.')
      File.write(File.join(dir, 'final.md'), 'Clear in 3 to 7 days.')

      stdout, stderr, status = Open3.capture3('bash', WRAPPER, '--original', 'orig.md', '--final', 'final.md', chdir: dir)
      assert status.success?, stderr
      assert_includes stdout, 'Humanize guard status: ok'
    end
  end

  def test_rejects_paths_outside_working_directory
    Dir.mktmpdir('seo-humanize-guard-proj') do |project|
      Dir.mktmpdir('seo-humanize-guard-out') do |outside|
        File.write(File.join(project, 'final.md'), 'Text.')
        File.write(File.join(outside, 'secret.md'), 'Secret.')

        stdout, stderr, status = run_cli('--original', File.join(outside, 'secret.md'), '--final', 'final.md', chdir: project)
        refute status.success?
        assert_empty stdout
        assert_includes stderr, 'outside the working directory'
      end
    end
  end
end
