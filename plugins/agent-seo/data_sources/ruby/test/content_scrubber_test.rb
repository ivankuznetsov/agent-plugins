# frozen_string_literal: true

require_relative 'test_helper'
require 'fileutils'
require 'tmpdir'

# Exercises the Ruby formatting audit and optional clean-write contract.
class ContentScrubberTest < Minitest::Test
  def setup
    @scrubber = AgentSeo::ContentScrubber.new
  end

  def test_audit_returns_unchanged_content_and_stats
    source = "Hello\u200Bworld—still here"
    audited, stats = @scrubber.scrub(source)

    assert_equal source, audited
    refute_same source, audited
    assert_equal 1, stats[:format_controls_detected]
    assert_equal 1, stats[:emdashes_detected]
    assert_equal false, stats[:content_changed]
  end

  def test_audit_counts_multiple_format_controls_without_removing_them
    source = "\uFEFFHello\u200Bworld\u2060\u0890\u{110BD}"
    audited, stats = @scrubber.scrub(source)

    assert_equal source, audited
    assert_equal 5, stats[:format_controls_detected]
  end

  def test_audit_reports_unicode_character_locations
    source = "éclair\u200B—ok\nnext\u0890line"
    _audited, stats = @scrubber.scrub(source)

    assert_equal [
      { kind: 'format_control', codepoint: 'U+200B', line: 1, column: 7 },
      { kind: 'em_dash', codepoint: 'U+2014', line: 1, column: 8 },
      { kind: 'format_control', codepoint: 'U+0890', line: 2, column: 5 }
    ], stats[:findings]
  end

  def test_audit_preserves_unicode_text
    source = "こんにちは世界\u200B日本語テスト"
    audited, stats = @scrubber.scrub(source)

    assert_equal source, audited
    assert_equal 1, stats[:format_controls_detected]
  end

  def test_clean_content_reports_zero_findings
    source = 'This is ordinary text with a regular hyphen.'
    audited, stats = @scrubber.scrub(source)

    assert_equal source, audited
    assert_equal 0, stats[:format_controls_detected]
    assert_equal 0, stats[:emdashes_detected]
  end

  def test_scrub_content_compatibility_helper_is_read_only
    source = "Keep\u200Bthis—unchanged"
    assert_equal source, AgentSeo::ContentScrubber.scrub_content(source)
  end

  def test_scrub_file_does_not_modify_source
    in_project_dir do |dir|
      path = File.join(dir, 'drafts', 'article.md')
      write_markdown(path, "Keep\u200Bthis—unchanged")

      stats = AgentSeo::ContentScrubber.scrub_file('drafts/article.md')

      assert_equal "Keep\u200Bthis—unchanged", File.read(path, encoding: 'UTF-8')
      assert_equal 1, stats[:format_controls_detected]
      assert_equal 1, stats[:emdashes_detected]
    end
  end

  def test_scrub_file_accepts_absolute_path_inside_project
    in_project_dir do |dir|
      path = File.join(dir, 'article.md')
      write_markdown(path, "Hello\u200B")

      assert_equal 1, AgentSeo::ContentScrubber.scrub_file(path)[:format_controls_detected]
    end
  end

  def test_clean_removes_format_controls_and_replaces_em_dashes
    source = "Hello\u200Bworld—still here"
    cleaned, stats = @scrubber.clean(source)

    assert_equal 'Helloworld - still here', cleaned
    assert_equal true, stats[:content_changed]
    assert_equal 1, stats[:format_controls_detected]
    assert_equal 1, stats[:emdashes_detected]
    assert_equal source, @scrubber.scrub(source).first
  end

  def test_clean_content_helper_returns_cleaned_text
    source = "Keep\u200Bthis—changed"
    assert_equal 'Keepthis - changed', AgentSeo::ContentScrubber.clean_content(source)
    assert_equal source, AgentSeo::ContentScrubber.scrub_content(source)
  end

  def test_clean_collapses_spaced_em_dashes
    assert_equal 'left - right', AgentSeo::ContentScrubber.clean_content('left — right')
  end

  def test_clean_preserves_newlines_around_em_dashes
    source = "First paragraph—\n\nSecond paragraph."
    assert_equal "First paragraph -\n\nSecond paragraph.", AgentSeo::ContentScrubber.clean_content(source)
  end

  def test_scrub_file_with_output_writes_new_file_and_leaves_source
    in_project_dir do |dir|
      write_markdown(File.join(dir, 'article.md'), "Keep\u200Bthis—unchanged")

      stats = AgentSeo::ContentScrubber.scrub_file('article.md', output_path: 'rewrites/article-scrubbed.md')

      assert_equal "Keep\u200Bthis—unchanged", File.read('article.md', encoding: 'UTF-8')
      assert_equal 'Keepthis - unchanged', File.read('rewrites/article-scrubbed.md', encoding: 'UTF-8')
      assert_equal true, stats[:content_changed]
      assert_equal File.expand_path('rewrites/article-scrubbed.md'), stats[:output_path]
    end
  end

  def test_scrub_file_clean_defaults_to_rewrites
    in_project_dir do |_dir|
      write_markdown(File.join(Dir.pwd, 'drafts', 'topic.md'), "Hello\u200B")

      stats = AgentSeo::ContentScrubber.scrub_file('drafts/topic.md', clean: true)

      assert_equal "Hello\u200B", File.read('drafts/topic.md', encoding: 'UTF-8')
      assert_equal 'Hello', File.read('rewrites/topic-scrubbed.md', encoding: 'UTF-8')
      assert_equal File.expand_path('rewrites/topic-scrubbed.md'), stats[:output_path]
    end
  end

  def test_scrub_file_refuses_to_overwrite_existing_output
    in_project_dir do |_dir|
      write_markdown(File.join(Dir.pwd, 'article.md'), "Hello\u200B")
      write_markdown(File.join(Dir.pwd, 'rewrites', 'existing.md'), 'already here')

      error = assert_raises(ArgumentError) do
        AgentSeo::ContentScrubber.scrub_file('article.md', output_path: 'rewrites/existing.md')
      end
      assert_includes error.message, 'overwrite'
      assert_equal 'already here', File.read('rewrites/existing.md', encoding: 'UTF-8')
    end
  end

  def test_scrub_file_allows_in_place_write_when_output_is_the_input_path
    in_project_dir do |_dir|
      write_markdown(File.join(Dir.pwd, 'article.md'), "Hello\u200B—there")

      stats = AgentSeo::ContentScrubber.scrub_file('article.md', output_path: 'article.md')

      assert_equal 'Hello - there', File.read('article.md', encoding: 'UTF-8')
      assert_equal true, stats[:content_changed]
    end
  end

  def test_scrub_file_rejects_output_outside_project
    Dir.mktmpdir('agent-seo-outside') do |outside|
      in_project_dir do |_dir|
        write_markdown(File.join(Dir.pwd, 'article.md'), 'Hello')
        dest = File.join(outside, 'cleaned.md')

        error = assert_raises(AgentSeo::ContentScrubber::PathNotAllowedError) do
          AgentSeo::ContentScrubber.scrub_file('article.md', output_path: dest)
        end
        assert_includes error.message, 'outside the working directory'
        refute File.exist?(dest)
      end
    end
  end

  def test_scrub_file_rejects_output_traversal
    Dir.mktmpdir('agent-seo-outside') do |outside|
      in_project_dir do |_dir|
        write_markdown(File.join(Dir.pwd, 'article.md'), 'Hello')
        dest = File.join('..', File.basename(outside), 'cleaned.md')

        error = assert_raises(AgentSeo::ContentScrubber::PathNotAllowedError) do
          AgentSeo::ContentScrubber.scrub_file('article.md', output_path: dest)
        end
        assert_includes error.message, 'outside the working directory'
        refute File.exist?(File.join(outside, 'cleaned.md'))
      end
    end
  end

  def test_scrub_file_rejects_non_markdown_input
    in_project_dir do |dir|
      File.write(File.join(dir, 'article.txt'), 'text')

      error = assert_raises(ArgumentError) { AgentSeo::ContentScrubber.scrub_file('article.txt') }
      assert_includes error.message, 'only .md or .markdown'
    end
  end

  def test_scrub_file_rejects_symlink
    in_project_dir do |dir|
      write_markdown(File.join(dir, 'article.md'), 'text')
      File.symlink('article.md', File.join(dir, 'linked.md'))

      error = assert_raises(ArgumentError) { AgentSeo::ContentScrubber.scrub_file('linked.md') }
      assert_includes error.message, 'symlink'
    end
  end

  def test_scrub_file_rejects_parent_directory_traversal
    Dir.mktmpdir('agent-seo-outside') do |outside|
      write_markdown(File.join(outside, 'secret.md'), 'outside')

      in_project_dir do |dir|
        relative = File.join('..', File.basename(outside), 'secret.md')
        assert_path_rejected(relative)
        assert_path_rejected(File.join(dir, '..', File.basename(outside), 'secret.md'))
      end
    end
  end

  def test_scrub_file_rejects_absolute_path_outside_project
    Dir.mktmpdir('agent-seo-outside') do |outside|
      path = File.join(outside, 'secret.md')
      write_markdown(path, 'outside')

      in_project_dir { assert_path_rejected(path) }
    end
  end

  def test_scrub_file_rejects_symlinked_directory_that_escapes_project
    Dir.mktmpdir('agent-seo-outside') do |outside|
      write_markdown(File.join(outside, 'secret.md'), 'outside')

      in_project_dir do |dir|
        File.symlink(outside, File.join(dir, 'escape'))
        assert_path_rejected('escape/secret.md')
      end
    end
  end

  def test_scrub_file_allows_symlinked_directory_that_stays_inside_project
    in_project_dir do |dir|
      write_markdown(File.join(dir, 'drafts', 'article.md'), "Hello\u200B")
      File.symlink('drafts', File.join(dir, 'alias'))

      assert_equal 1, AgentSeo::ContentScrubber.scrub_file('alias/article.md')[:format_controls_detected]
    end
  end

  def test_path_rejection_is_an_argument_error_for_cli_handling
    assert_operator AgentSeo::ContentScrubber::PathNotAllowedError, :<, ArgumentError
  end

  private

  def in_project_dir
    Dir.mktmpdir('agent-seo-project') do |dir|
      Dir.chdir(dir) { yield File.realpath(dir) }
    end
  end

  def write_markdown(path, content)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content, encoding: 'UTF-8')
  end

  def assert_path_rejected(path)
    error = assert_raises(AgentSeo::ContentScrubber::PathNotAllowedError) do
      AgentSeo::ContentScrubber.scrub_file(path)
    end
    assert_includes error.message, 'outside the working directory'
  end
end
