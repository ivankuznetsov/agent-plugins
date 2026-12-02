# frozen_string_literal: true

require_relative 'test_helper'
require 'digest'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'fileutils'

# Exercises the command-line formatting audit contract in a separate process.
class SeoScrubCliTest < Minitest::Test
  CLI = File.expand_path('../bin/seo-scrub', __dir__)

  def test_json_audit_reports_locations_without_mutating_file
    with_markdown_file do |path, _source|
      stdout, stderr, status = run_cli('--file', path, '--json', chdir: File.dirname(path))
      payload = JSON.parse(stdout)

      assert status.success?, stderr
      assert_empty stderr
      assert_equal false, payload.fetch('content_changed')
      assert_equal 2, payload.fetch('findings').length
      assert_equal({ 'kind' => 'format_control', 'codepoint' => 'U+200B', 'line' => 1, 'column' => 7 },
                   payload.fetch('findings').first)
    end
  end

  def test_json_audit_does_not_mutate_file
    with_markdown_file do |path, source|
      before = Digest::SHA256.file(path).hexdigest
      _stdout, _stderr, status = run_cli('--file', path, '--json', chdir: File.dirname(path))

      assert status.success?
      assert_equal before, Digest::SHA256.file(path).hexdigest
      assert_equal source, File.read(path, encoding: 'UTF-8')
    end
  end

  def test_human_audit_reports_to_stdout
    stdout, stderr, status = run_cli(stdin_data: "Keep\u0890this—unchanged")

    assert status.success?, stderr
    assert_empty stderr
    assert_includes stdout, 'U+0890 format_control at line 1, column 5'
    assert_includes stdout, 'U+2014 em_dash at line 1, column 10'
    assert_includes stdout, 'Content changed: no'
  end

  def test_rejects_non_markdown_directory_symlink_and_missing_paths
    Dir.mktmpdir('agent-seo-cli-invalid') do |directory|
      invalid_inputs(directory).each { |path, message| assert_cli_rejects(path, message, chdir: directory) }
    end
  end

  def test_rejects_paths_outside_the_working_directory
    Dir.mktmpdir('agent-seo-cli-project') do |project|
      Dir.mktmpdir('agent-seo-cli-outside') do |outside|
        outside_path = File.join(outside, 'secret.md')
        File.write(outside_path, 'outside', encoding: 'UTF-8')
        relative = File.join('..', File.basename(outside), 'secret.md')

        [outside_path, relative].each { |path| assert_cli_rejects(path, 'outside the working directory', chdir: project) }
      end
    end
  end

  def test_output_flag_writes_cleaned_copy_inside_project
    in_project_dir do |_dir|
      File.write('article.md', "Keep\u200Bthis—unchanged", encoding: 'UTF-8')
      stdout, stderr, status = run_cli('--file', 'article.md', '--output', 'rewrites/cleaned.md', '--json', chdir: Dir.pwd)
      payload = JSON.parse(stdout)

      assert status.success?, stderr
      assert_empty stderr
      assert_equal true, payload.fetch('content_changed')
      assert_equal "Keep\u200Bthis—unchanged", File.read('article.md', encoding: 'UTF-8')
      assert_equal 'Keepthis - unchanged', File.read('rewrites/cleaned.md', encoding: 'UTF-8')
    end
  end

  def test_clean_flag_defaults_to_rewrites
    in_project_dir do |_dir|
      File.write('topic.md', "Hello\u200B", encoding: 'UTF-8')
      _stdout, stderr, status = run_cli('--file', 'topic.md', '--clean', chdir: Dir.pwd)

      assert status.success?, stderr
      assert_equal 'Hello', File.read('rewrites/topic-scrubbed.md', encoding: 'UTF-8')
      assert_equal "Hello\u200B", File.read('topic.md', encoding: 'UTF-8')
    end
  end

  def test_output_flag_rejects_path_outside_working_directory
    Dir.mktmpdir('agent-seo-cli-outside') do |outside|
      in_project_dir do |_dir|
        File.write('article.md', 'Hello', encoding: 'UTF-8')
        dest = File.join(outside, 'cleaned.md')
        stdout, stderr, status = run_cli('--file', 'article.md', '--output', dest, '--json', chdir: Dir.pwd)

        refute status.success?
        assert_empty stdout
        assert_includes stderr, 'outside the working directory'
        refute File.exist?(dest)
      end
    end
  end

  def test_output_flag_refuses_to_overwrite_existing_file
    in_project_dir do |_dir|
      File.write('article.md', "Hello\u200B", encoding: 'UTF-8')
      FileUtils.mkdir_p('rewrites')
      File.write('rewrites/cleaned.md', 'already', encoding: 'UTF-8')
      stdout, stderr, status = run_cli('--file', 'article.md', '--output', 'rewrites/cleaned.md', chdir: Dir.pwd)

      refute status.success?
      assert_empty stdout
      assert_includes stderr, 'overwrite'
      assert_equal 'already', File.read('rewrites/cleaned.md', encoding: 'UTF-8')
    end
  end

  def in_project_dir
    Dir.mktmpdir('agent-seo-cli-project') do |dir|
      Dir.chdir(dir) { yield File.realpath(dir) }
    end
  end

  private

  def assert_cli_rejects(path, message, chdir: nil)
    stdout, stderr, status = run_cli('--file', path, '--json', chdir: chdir)
    refute status.success?, path
    assert_empty stdout
    assert_includes stderr, message
    refute_includes stderr, 'from '
  end

  def run_cli(*arguments, stdin_data: '', chdir: nil)
    options = { stdin_data: stdin_data }
    options[:chdir] = chdir if chdir
    Open3.capture3(RbConfig.ruby, CLI, *arguments, **options)
  end

  def invalid_inputs(directory)
    text_path = File.join(directory, 'article.txt')
    markdown_path = File.join(directory, 'article.md')
    link_path = File.join(directory, 'linked.md')
    File.write(text_path, 'text', encoding: 'UTF-8')
    File.write(markdown_path, 'markdown', encoding: 'UTF-8')
    File.symlink(markdown_path, link_path)
    { text_path => 'only .md or .markdown', directory => 'regular file',
      link_path => 'symlink', File.join(directory, 'missing.md') => 'No such file' }
  end

  def with_markdown_file
    Dir.mktmpdir('agent-seo-cli-test') do |directory|
      path = File.join(directory, 'article.md')
      source = "éclair\u200B—ok\n"
      File.write(path, source, encoding: 'UTF-8')
      yield path, source
    end
  end
end
