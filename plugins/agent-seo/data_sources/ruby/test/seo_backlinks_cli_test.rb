# frozen_string_literal: true

require_relative 'test_helper'
require 'open3'
require 'rbconfig'
require 'tmpdir'

class SeoBacklinksCliTest < Minitest::Test
  CLI = File.expand_path('../bin/seo-backlinks', __dir__)
  CLEAN_ENV = { 'AHREFS_API_KEY' => nil }.freeze

  def run_cli(*arguments, chdir:, env: CLEAN_ENV)
    Open3.capture3(env, RbConfig.ruby, CLI, *arguments, chdir: chdir)
  end

  def with_files
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'site.csv'), BacklinkReportTest::SITE_CSV)
      File.write(File.join(dir, 'rival.csv'), BacklinkReportTest::RIVAL_CSV)
      yield dir
    end
  end

  def test_requires_domain
    with_files do |dir|
      _out, err, status = run_cli(chdir: dir)

      refute status.success?
      assert_includes err, '--domain is required'
    end
  end

  def test_csv_report_with_gap
    with_files do |dir|
      out, err, status = run_cli('-d', 'mysite.com', '--csv', 'site.csv', '--competitor-csv', 'rival.com=rival.csv',
                                 '--json', chdir: dir)
      payload = JSON.parse(out)

      assert status.success?, err
      assert_equal 3, payload['referring_domain_count']
      assert payload['competitor_gap']['available']
      assert_equal false, payload['sent']
    end
  end

  def test_ahrefs_selected_without_key_is_labelled_and_calls_nothing
    with_files do |dir|
      out, err, status = run_cli('-d', 'mysite.com', '--csv', 'site.csv', '--ahrefs', '--json', chdir: dir)
      payload = JSON.parse(out)
      api = payload['sources'].find { |s| s['name'] == 'ahrefs api' }

      assert status.success?, err
      assert_equal 'not_configured', api['status']
    end
  end

  def test_no_source_selected_reports_missing_and_exits_zero
    with_files do |dir|
      out, _err, status = run_cli('-d', 'mysite.com', chdir: dir)

      assert status.success?
      assert_includes out, 'Missing source'
    end
  end

  def test_drafts_written_under_output_and_never_overwritten
    with_files do |dir|
      args = ['-d', 'mysite.com', '--csv', 'site.csv', '--competitor-csv', 'rival.com=rival.csv', '--drafts']
      out, err, status = run_cli(*args, chdir: dir)
      files = Dir[File.join(dir, 'output', 'backlink-outreach-*.md')]

      assert status.success?, err
      assert_equal 1, files.length
      assert_includes File.read(files.first), 'NOT SENT'
      assert_includes out, 'nothing sent'

      _out, err2, status2 = run_cli(*args, chdir: dir)

      refute status2.success?
      assert_includes err2, 'refusing to overwrite'
    end
  end

  def test_refuses_paths_outside_working_directory
    with_files do |dir|
      Dir.mktmpdir do |other|
        File.write(File.join(other, 'x.csv'), "Domain\na.com\n")
        _out, err, status = run_cli('-d', 'mysite.com', '--csv', File.join(other, 'x.csv'), chdir: dir)

        refute status.success?
        assert_includes err, 'outside the working directory'
      end
    end
  end
end
