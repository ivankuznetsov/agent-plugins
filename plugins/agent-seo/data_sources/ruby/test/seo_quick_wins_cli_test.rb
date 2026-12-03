# frozen_string_literal: true

require_relative 'test_helper'
require 'open3'
require 'rbconfig'

class SeoQuickWinsCliTest < Minitest::Test
  CLI = File.expand_path('../bin/seo-quick-wins', __dir__)
  CLEAN_ENV = { 'GSC_SITE_URL' => nil, 'GSC_CREDENTIALS_PATH' => nil, 'AHREFS_API_KEY' => nil,
                'GA4_PROPERTY_ID' => nil, 'DATAFORSEO_LOGIN' => nil }.freeze

  def run_cli(*arguments)
    Open3.capture3(CLEAN_ENV, RbConfig.ruby, CLI, *arguments)
  end

  def test_no_source_selected_calls_nothing
    out, _err, status = run_cli('--json')
    payload = JSON.parse(out)

    assert status.success?
    assert_equal 'no_source_selected', payload['status']
  end

  def test_selected_but_unconfigured_sources_are_labelled_missing
    out, err, status = run_cli('--gsc', '--ahrefs', '--json')
    payload = JSON.parse(out)

    assert status.success?, err
    assert_equal %w[gsc ahrefs], payload['selected_sources']
    assert(payload['missing_sources'].any? { |m| m.include?('search console') })
    assert(payload['missing_sources'].any? { |m| m.include?('ahrefs') })
  end
end
