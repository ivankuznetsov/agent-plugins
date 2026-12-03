# frozen_string_literal: true

require_relative 'test_helper'

class BacklinkReportTest < Minitest::Test
  SITE_CSV = <<~CSV
    Domain,Domain rating,Backlinks,First seen,Lost
    a.com,70,5,2026-11-25,
    b.com,30,2,2026-01-01,2026-11-28
    c.org,55,1,2026-01-01,
  CSV

  RIVAL_CSV = <<~CSV
    Referring page URL,Domain rating,Links to target
    https://www.a.com/x,70,1
    https://new.io/p,62,3
    https://old.net/p,41,1
    https://b.com/z,30,1
  CSV

  # Records calls and never touches the network.
  class FakeAhrefs
    attr_reader :calls

    def initialize(fail_on: nil)
      @calls = []
      @fail_on = fail_on
    end

    def get_domain_rating(domain, **)
      track(:get_domain_rating, domain)
      { domain_rating: { domain_rating: 48.0, ahrefs_rank: 1234 } }
    end

    def get_backlinks_stats(domain, **)
      track(:get_backlinks_stats, domain)
      { metrics: { live: 900, live_refdomains: 120 } }
    end

    def get_referring_domains(domain, limit: 100, **)
      track(:get_referring_domains, domain, limit)
      if domain == 'example.com'
        { refdomains: [{ domain: 'x.com', domain_rating: 82, backlinks: 4 },
                       { domain: 'y.com', domain_rating: 12, backlinks: 1 }] }
      else
        { refdomains: [{ domain: 'x.com', domain_rating: 82, backlinks: 2 },
                       { domain: 'z.com', domain_rating: 66, backlinks: 9 }] }
      end
    end

    def get_organic_competitors(domain, **)
      track(:get_organic_competitors, domain)
      { competitors: [{ domain: 'rival.com' }, { domain: 'example.com' }, { domain: 'other.com' }] }
    end

    private

    def track(name, *args)
      @calls << [name, *args]
      raise ApiErrorStub, "boom key=SECRET123" if @fail_on == name
    end
  end

  class ApiErrorStub < StandardError; end

  def report_for(csv: SITE_CSV, as_of: '2026-12-02', **opts)
    r = AgentSeo::BacklinkReport.new(domain: 'https://www.MySite.com/blog', as_of: as_of, **opts)
    r.load_site_export(csv) if csv
    r
  end

  def test_normalizes_domain
    assert_equal 'mysite.com', AgentSeo::BacklinkReport.normalize_domain('https://www.MySite.com/blog?x=1')
    assert_equal 'a.com', AgentSeo::BacklinkReport.normalize_domain('a.com:8080/p')
  end

  def test_count_distribution_and_top_domains_from_export
    result = report_for.report

    assert_equal 3, result[:referring_domain_count]
    assert_equal 1, result[:dr_distribution]['20-39']
    assert_equal 1, result[:dr_distribution]['40-59']
    assert_equal 1, result[:dr_distribution]['60-79']
    assert_equal %w[a.com c.org], result[:top_referring_domains].map { |d| d[:domain] }
    assert_equal false, result[:sent]
  end

  def test_new_and_lost_with_dates_and_window
    nl = report_for(window_days: 30).report[:new_and_lost]

    assert nl[:available]
    assert_equal ['a.com'], nl[:new].map { |d| d[:domain] }
    assert_equal ['b.com'], nl[:lost].map { |d| d[:domain] }
  end

  def test_new_and_lost_unavailable_without_dates
    csv = "Domain,DR\na.com,50\n"
    nl = report_for(csv: csv).report[:new_and_lost]

    refute nl[:available]
    assert_match(/no first-seen/, nl[:reason])
  end

  def test_competitor_gap_excludes_domains_that_link_to_the_site
    r = report_for
    r.load_competitor_export('rival.com', RIVAL_CSV)
    gap = r.report[:competitor_gap]
    names = gap[:domains].map { |d| d[:domain] }

    assert gap[:available]
    assert_includes names, 'new.io'
    assert_includes names, 'old.net'
    refute_includes names, 'a.com'
    # b.com is lost for the site, so it counts as a gap.
    assert_includes names, 'b.com'
    assert_equal ['rival.com'], gap[:domains].first[:links_to]
  end

  def test_competitor_gap_unavailable_without_competitors
    gap = report_for.report[:competitor_gap]

    refute gap[:available]
    assert_includes report_for.report[:missing_sources].join, 'competitor'
  end

  def test_parses_utf16_tab_separated_ahrefs_export
    tsv = "Domain\tDomain rating\tBacklinks\r\nq.com\t44\t3\r\n"
    utf16 = "\xFF\xFE".b + tsv.encode('UTF-16LE').b
    result = report_for(csv: utf16).report

    assert_equal 1, result[:referring_domain_count]
    assert_equal 44, result[:top_referring_domains].first[:dr]
  end

  def test_quoted_fields_with_commas
    csv = "Domain,Domain rating,Notes\n\"a.com\",50,\"hello, world\"\n"

    assert_equal 1, report_for(csv: csv).report[:referring_domain_count]
  end

  def test_api_path_uses_the_four_client_methods
    fake = FakeAhrefs.new
    r = AgentSeo::BacklinkReport.new(domain: 'example.com', as_of: '2026-12-02')
    r.load_api(fake, max_competitors: 1)
    result = r.report
    names = fake.calls.map(&:first)

    %i[get_domain_rating get_backlinks_stats get_referring_domains get_organic_competitors].each do |m|
      assert_includes names, m
    end
    assert_equal 48.0, result[:domain_rating]
    assert_equal 2, result[:referring_domain_count]
    # competitors came from get_organic_competitors, excluding the site itself
    assert_equal ['rival.com'], result[:competitor_gap][:competitors]
    assert_equal ['z.com'], result[:competitor_gap][:domains].map { |d| d[:domain] }
    assert_equal 120, result[:backlink_stats][:live_refdomains]
  end

  def test_api_named_competitors_skip_organic_competitor_lookup
    fake = FakeAhrefs.new
    AgentSeo::BacklinkReport.new(domain: 'example.com').load_api(fake, competitors: ['https://www.rival.com/'])

    refute_includes fake.calls.map(&:first), :get_organic_competitors
    assert_includes fake.calls, [:get_referring_domains, 'rival.com', 100]
  end

  def test_api_failure_is_labelled_and_key_is_redacted
    original_key = ENV.fetch('AHREFS_API_KEY', nil)
    ENV['AHREFS_API_KEY'] = 'SECRET123'
    fake = FakeAhrefs.new(fail_on: :get_domain_rating)
    r = AgentSeo::BacklinkReport.new(domain: 'example.com')
    r.load_api(fake)
    result = r.report
    failed = result[:sources].find { |s| s[:name] == 'ahrefs domain rating' }

    assert_equal 'error', failed[:status]
    refute_includes JSON.generate(result), 'SECRET123'
    assert_equal 2, result[:referring_domain_count], 'other endpoints still ran'
  ensure
    original_key ? ENV['AHREFS_API_KEY'] = original_key : ENV.delete('AHREFS_API_KEY')
  end

  def test_api_rows_note_that_new_and_lost_needs_an_export
    r = AgentSeo::BacklinkReport.new(domain: 'example.com')
    r.load_api(FakeAhrefs.new)
    result = r.report

    refute result[:new_and_lost][:available]
    assert(result[:notes].any? { |n| n.include?('export') })
  end

  def test_empty_report_labels_missing_sources
    result = AgentSeo::BacklinkReport.new(domain: 'example.com').report

    assert_equal 0, result[:referring_domain_count]
    assert_match(/referring domains/, result[:missing_sources].first)
  end

  def test_outreach_drafts_are_drafts_only_with_placeholders
    r = report_for
    r.load_competitor_export('rival.com', RIVAL_CSV)
    drafts = r.outreach_drafts

    assert_includes drafts, 'DRAFTS ONLY'
    assert_includes drafts, 'NOT SENT'
    assert_includes drafts, '[find the right editor or owner'
    refute_match(/@[a-z0-9.-]+\.[a-z]{2,}/i, drafts, 'no email addresses are invented')
    refute_includes drafts, "\u2014"
  end

  def test_no_drafts_without_gap_targets
    assert_includes report_for.outreach_drafts, 'no drafts were written'
  end

  def test_report_lines_say_nothing_was_sent
    lines = AgentSeo::BacklinkReport.report_lines(report_for.report)

    assert(lines.any? { |l| l.include?('Nothing was sent') })
  end

  def test_requires_domain
    assert_raises(ArgumentError) { AgentSeo::BacklinkReport.new(domain: ' ') }
  end

  def test_parses_non_ascii_utf8_export_without_encoding_error
    csv = "Domain,Domain rating,Notes\ncafé.example,52,über\n"
    result = report_for(csv: csv).report

    assert_equal 'ok', result[:sources].first[:status]
    assert_equal 1, result[:referring_domain_count]
    assert_equal 'café.example', result[:top_referring_domains].first[:domain]
  end

  def test_buckets_fractional_dr_near_bucket_edges
    csv = "Domain,Domain rating,Backlinks\na.com,19.5,1\nb.com,79.9,1\nc.com,100.0,1\n"
    dist = report_for(csv: csv).report[:dr_distribution]

    assert_equal 1, dist['0-19']
    assert_equal 1, dist['60-79']
    assert_equal 1, dist['80-100']
    assert_equal 0, dist['unknown']
  end

  def test_redacts_whitespace_padded_api_key
    original_key = ENV.fetch('AHREFS_API_KEY', nil)
    ENV['AHREFS_API_KEY'] = "  SECRET123\n"
    r = AgentSeo::BacklinkReport.new(domain: 'example.com')
    r.load_api(FakeAhrefs.new(fail_on: :get_domain_rating))

    refute_includes JSON.generate(r.report), 'SECRET123'
  ensure
    original_key ? ENV['AHREFS_API_KEY'] = original_key : ENV.delete('AHREFS_API_KEY')
  end
end
