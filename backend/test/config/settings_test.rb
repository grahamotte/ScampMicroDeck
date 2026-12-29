require "test_helper"

class SettingsTest < ActiveSupport::TestCase
  def setup
    super
    @local_domain = ENV.delete("LOCAL_DOMAIN")
  end

  def teardown
    ENV["LOCAL_DOMAIN"] = @local_domain
    Settings.instance_variable_set(:@all, nil)
  end

  def test_reads_root_config
    assert_equal File.expand_path("../../../config.json", __dir__), Settings.path
    assert_equal JSON.parse(File.read(Settings.path), symbolize_names: true), Settings.all
  end

  def test_rails_max_threads_is_optional
    Settings.instance_variable_set(:@all, { database: "sample" })

    assert_nil Settings.rails_max_threads

    Settings.instance_variable_set(:@all, { database: "sample", railsMaxThreads: 8 })

    assert_equal 8, Settings.rails_max_threads
  end

  def test_api_token_prefix_defaults_to_the_database
    Settings.instance_variable_set(:@all, { database: "sample" })

    assert_equal "sample", Settings.api_token_prefix

    Settings.instance_variable_set(:@all, { database: "sample", apiTokenPrefix: "sp" })

    assert_equal "sp", Settings.api_token_prefix
  end

  def test_root
    assert_equal File.expand_path("../../..", __dir__), Settings.root
  end

  def test_test_database_for_main_checkout
    configure

    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, ".git"))

      assert_equal "sample_test", Settings.test_database(dir)
    end
  end

  def test_test_database_for_worktree
    configure

    Dir.mktmpdir do |dir|
      checkout = File.join(dir, "Sample-moto.175")
      Dir.mkdir(checkout)
      File.write(File.join(checkout, ".git"), "gitdir: /tmp/x")

      assert_equal "sample_test_sample_moto_175", Settings.test_database(checkout)
    end
  end

  def test_test_database_fits_parallel_worker_suffix
    configure

    Dir.mktmpdir do |dir|
      checkout = File.join(dir, "a" * 80)
      Dir.mkdir(checkout)
      File.write(File.join(checkout, ".git"), "gitdir: /tmp/x")

      assert_equal "sample_test_#{"a" * 44}", Settings.test_database(checkout)
    end
  end

  def test_development_database_for_main_checkout
    configure

    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, ".git"))

      assert_equal "sample_development", Settings.development_database(dir)
      assert_equal "sample_development", Settings.main_development_database
    end
  end

  def test_development_database_for_worktree
    configure

    Dir.mktmpdir do |dir|
      checkout = File.join(dir, "moto-175")
      Dir.mkdir(checkout)
      File.write(File.join(checkout, ".git"), "gitdir: /tmp/x")

      assert_equal "sample_development_moto_175", Settings.development_database(checkout)
    end
  end

  def test_partial_database_fits_postgres_name_limit
    configure

    Dir.mktmpdir do |dir|
      checkout = File.join(dir, "a" * 80)
      Dir.mkdir(checkout)
      File.write(File.join(checkout, ".git"), "gitdir: /tmp/x")
      name = Settings.partial_database(Settings.development_database(checkout))

      assert_equal "sample_development_#{"a" * 37}_copy", name
      assert_operator name.length, :<=, 63
    end
  end

  def test_stale_databases
    configure

    Dir.mktmpdir do |dir|
      main = File.join(dir, "Sample")
      live = File.join(dir, "Sample-live-1")
      Dir.mkdir(main)
      Dir.mkdir(File.join(main, ".git"))
      Dir.mkdir(live)
      File.write(File.join(live, ".git"), "gitdir: /tmp/x")
      stale = [
        "sample_test_sample_live",
        "sample_test_sample_gone",
        "sample_test_sample_gone_1",
        "sample_development_sample_live",
        "sample_development_sample_gone",
        "sample_development_sample_gone_copy",
      ]
      current = [
        "postgres",
        "sample_development",
        "sample_development_sample_live_1",
        "sample_development_sample_live_1_copy",
        "sample_production",
        "sample_test",
        "sample_test_0",
        "sample_test_sample_live_1",
        "sample_test_sample_live_1_2",
        "other_test_sample_gone",
        "other_development_sample_gone",
      ]

      assert_equal stale, Settings.stale_databases(current + stale, [ main, live ])
    end
  end

  def test_local_domain_uses_domain_label
    configure

    assert_equal "example.localhost", Settings.local_domain
  end

  def test_local_domain_uses_database_without_domain
    configure(domain: "")

    assert_equal "sample.localhost", Settings.local_domain
  end

  def test_local_domain_prefers_local_domain
    configure
    ENV["LOCAL_DOMAIN"] = "custom"

    assert_equal "custom.localhost", Settings.local_domain
  end

  def test_local_domain_ignores_blank_local_domain
    configure
    ENV["LOCAL_DOMAIN"] = ""

    assert_equal "example.localhost", Settings.local_domain
  end

  def test_url
    configure

    assert_equal "https://api.example.com", Settings.url("api")
    assert_equal "https://example.com", Settings.url("website")
  end

  def test_development_url
    configure

    assert_equal "https://api.example.localhost", Settings.development_url("api")
    assert_equal "https://example.localhost", Settings.development_url("website")
  end

  def test_urls_are_nil_without_subdomain
    configure

    assert_nil Settings.url("missing")
    assert_nil Settings.development_url("missing")
  end

  def test_origins_exclude_backend_subdomains
    configure

    assert_equal(
      [ "https://example.com", "https://www.example.com", "https://app.example.com" ],
      Settings.origins,
    )
  end

  def test_development_origins
    configure
    origins = Settings.development_origins

    assert(origins.any? { |x| x.match?("https://app.example.localhost") })
    assert(origins.any? { |x| x.match?("https://example.localhost") })
    refute(origins.any? { |x| x.match?("https://app.other.localhost") })
    refute(origins.any? { |x| x.match?("https://example.localhost.evil.com") })
  end

  private

  def configure(domain: "example.com")
    Settings.instance_variable_set(
      :@all,
      {
        domain:,
        database: "sample",
        subdomains: [
          { name: "website", subdomains: [ "", "www" ], source: "website" },
          { name: "app", subdomains: [ "app" ], source: "frontend" },
          { name: "api", subdomains: [ "api" ], source: "backend" },
          { name: "jobs", subdomains: [ "jobs" ], source: "backend" },
        ],
      },
    )
  end
end
