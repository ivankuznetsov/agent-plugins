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

  def test_json_output_reports_clean_and_warn_states_with_strict_exit_codes
    Dir.mktmpdir('seo-humanize-guard') do |dir|
      File.write(File.join(dir, 'orig.md'), 'Fees are £10 per month at https://example.com/a.')
      File.write(File.join(dir, 'raw.md'), 'Monthly fees stay at £10 over at https://example.com/a.')
      File.write(File.join(dir, 'final.md'), 'Monthly fees stay at £10 over at https://example.com/a.')
      File.write(File.join(dir, 'drifted.md'), 'Subscription charges total £15 every cycle via https://example.com/b.')

      stdout, stderr, status = run_cli('--original', 'orig.md', '--raw', 'raw.md', '--final', 'final.md', '--strict', '--json', chdir: dir)
      assert status.success?, stderr
      payload = JSON.parse(stdout)
      assert_equal 'ok', payload['status']
      assert_equal false, payload['facts_changed']
      assert_equal false, payload['overlap']['exceeds_rewrite_threshold']

      stdout, stderr, status = run_cli('--original', 'orig.md', '--raw', 'raw.md', '--final', 'drifted.md', '--json', chdir: dir)
      assert status.success?, stderr
      assert_equal 'warn', JSON.parse(stdout)['status']

      stdout, stderr, status = run_cli('--original', 'orig.md', '--raw', 'raw.md', '--final', 'drifted.md', '--strict', '--json', chdir: dir)
      assert_equal 1, status.exitstatus
      assert_empty stderr
      payload = JSON.parse(stdout)
      assert_equal 'warn', payload['status']
      assert_equal true, payload['facts_changed']
      assert_equal true, payload['overlap']['exceeds_rewrite_threshold']
    end
  end

  def test_rejects_unexpected_positional_arguments_and_missing_required_flags
    Dir.mktmpdir('seo-humanize-guard-args') do |dir|
      File.write(File.join(dir, 'orig.md'), 'Hello.')
      File.write(File.join(dir, 'final.md'), 'Hello.')
      File.write(File.join(dir, 'raw.md'), 'Hello.')

      _stdout, stderr, status = run_cli('--original', 'orig.md', '--final', 'final.md', 'raw.md', chdir: dir)
      assert_equal 2, status.exitstatus
      assert_includes stderr, 'unexpected positional arguments'

      _stdout, stderr, status = run_cli('--original', 'orig.md', chdir: dir)
      assert_equal 2, status.exitstatus
      assert_includes stderr, '--original and --final are required'

      _stdout, stderr, status = run_cli('--original', 'orig.md', '--final', 'final.md', '--max-rewrite-ratio', '1.5', chdir: dir)
      assert_equal 2, status.exitstatus
      assert_includes stderr, 'between 0.0 and 1.0'
    end
  end

  def test_handles_invalid_utf8_cleanly_without_stack_trace
    Dir.mktmpdir('seo-humanize-guard-utf8') do |dir|
      File.binwrite(File.join(dir, 'bad.md'), "Hello \xFF\xFE world")
      File.write(File.join(dir, 'final.md'), 'Hello world')

      stdout, stderr, status = run_cli('--original', 'bad.md', '--final', 'final.md', chdir: dir)
      assert_equal 1, status.exitstatus
      assert_empty stdout
      assert_includes stderr, 'Error: invalid UTF-8'
      refute_includes stderr, '.rb:'
    end
  end

  def test_wrapper_script_runs_guard_and_ignores_poisoned_claude_plugin_root
    Dir.mktmpdir('seo-humanize-guard-wrap') do |dir|
      File.write(File.join(dir, 'orig.md'), 'Clear in 3 to 7 days.')
      File.write(File.join(dir, 'final.md'), 'Clear in 3 to 7 days.')

      env = { 'CLAUDE_PLUGIN_ROOT' => '/nonexistent/poisoned-plugin-root' }
      stdout, stderr, status = Open3.capture3(env, 'bash', WRAPPER, '--original', 'orig.md', '--final', 'final.md', chdir: dir)
      assert status.success?, stderr
      assert_includes stdout, 'Humanize guard status: ok'
    end
  end

  def test_rejects_symlinks_directories_and_paths_outside_working_directory
    Dir.mktmpdir('seo-humanize-guard-proj') do |project|
      Dir.mktmpdir('seo-humanize-guard-out') do |outside|
        File.write(File.join(project, 'final.md'), 'Text.')
        File.write(File.join(outside, 'secret.md'), 'Secret.')
        File.symlink(File.join(project, 'final.md'), File.join(project, 'link.md'))
        File.symlink(outside, File.join(project, 'escape-dir'))

        _stdout, stderr, status = run_cli('--original', File.join(outside, 'secret.md'), '--final', 'final.md', chdir: project)
        assert_equal 1, status.exitstatus
        assert_includes stderr, 'outside the working directory'

        _stdout, stderr, status = run_cli('--original', 'link.md', '--final', 'final.md', chdir: project)
        assert_equal 1, status.exitstatus
        assert_includes stderr, 'refuses symlinks'

        _stdout, stderr, status = run_cli('--original', 'escape-dir/secret.md', '--final', 'final.md', chdir: project)
        assert_equal 1, status.exitstatus
        assert_includes stderr, 'outside the working directory'
      end
    end
  end
end
