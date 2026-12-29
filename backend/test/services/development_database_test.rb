require "test_helper"

class DevelopmentDatabaseTest < ActiveSupport::TestCase
  class FakeConnection
    attr_reader :statements, :closed

    def initialize(databases)
      @databases = databases
      @statements = []
    end

    def exec(sql)
      @statements << sql
      Struct.new(:databases) { def column_values(_index) = databases }.new(@databases)
    end

    def exec_params(sql, params) = @statements << [ sql, params ]
    def close = @closed = true
  end

  def setup
    super
    @configurations = ActiveRecord::Base.configurations
    @migrations_paths = ActiveRecord::Migrator.migrations_paths
    @root = Settings.method(:root)
    @connect = PG.method(:connect)
    @capture3 = Open3.method(:capture3)
    @migrate_all = ActiveRecord::Tasks::DatabaseTasks.method(:migrate_all)
    @directory = Dir.mktmpdir
    @commands = []
    Settings.instance_variable_set(:@all, { database: "sample" })
  end

  def teardown
    pool = ActiveRecord::Base.connection_pool
    pool.singleton_class.remove_method(:migration_context) if pool.singleton_methods.include?(:migration_context)
    ActiveRecord::Base.configurations = @configurations
    ActiveRecord::Migrator.migrations_paths = @migrations_paths
    Settings.define_singleton_method(:root, @root)
    PG.define_singleton_method(:connect, @connect)
    Open3.define_singleton_method(:capture3, @capture3)
    ActiveRecord::Tasks::DatabaseTasks.define_singleton_method(:migrate_all, @migrate_all)
    Settings.instance_variable_set(:@all, nil)
    FileUtils.remove_entry(@directory)
  end

  def test_copies_the_main_database_into_a_new_worktree_database
    connection = configure([ "sample_development" ])

    _stdout, stderr = capture_io { DevelopmentDatabase.copy }

    assert_equal "Copying sample_development to sample_development_moto_1\n", stderr
    assert_equal(
      [
        [ "SELECT pg_advisory_lock(hashtext($1))", [ "sample_development_moto_1" ] ],
        "SELECT datname FROM pg_database",
        "SET client_min_messages TO warning",
        'DROP DATABASE IF EXISTS "sample_development_moto_1_copy"',
        'CREATE DATABASE "sample_development_moto_1_copy"',
        'ALTER DATABASE "sample_development_moto_1_copy" RENAME TO "sample_development_moto_1"',
      ],
      connection.statements,
    )
    assert_equal(
      [ [ "bash", "-c", DevelopmentDatabase::COPY, "bash", "sample_development", "sample_development_moto_1_copy" ] ],
      @commands,
    )
    assert connection.closed
  end

  def test_keeps_an_existing_worktree_database
    connection = configure([ "sample_development", "sample_development_moto_1" ])

    DevelopmentDatabase.copy

    assert_empty @commands
    assert connection.closed
  end

  def test_does_not_copy_a_missing_main_database
    connection = configure([ "postgres" ])

    DevelopmentDatabase.copy

    assert_empty @commands
    assert connection.closed
  end

  def test_does_not_copy_in_the_main_checkout
    connection = configure([], worktree: false)

    DevelopmentDatabase.copy

    assert_equal 1, connection.statements.size
    assert_empty @commands
    assert connection.closed
  end

  def test_does_not_copy_when_another_database_is_configured
    connection = configure([ "sample_development" ], database: "elsewhere")

    DevelopmentDatabase.copy

    assert_equal 1, connection.statements.size
    assert_empty @commands
    assert connection.closed
  end

  def test_failed_copy_never_becomes_the_worktree_database
    connection = configure([ "sample_development" ], success: false)

    capture_io do
      error = assert_raises(DevelopmentDatabase::CopyError) { DevelopmentDatabase.copy }
      assert_equal "Could not copy sample_development to sample_development_moto_1: broken", error.message
    end

    refute(connection.statements.any? { |x| x.to_s.include?("RENAME") })
    assert connection.closed
  end

  def test_prepare_copies_then_migrates_under_one_lock_without_writing_to_stdout
    connection = configure([ "sample_development" ])
    events = []
    commands = @commands
    stub_pending(true)
    ActiveRecord::Tasks::DatabaseTasks.define_singleton_method(:migrate_all) do
      events << [ commands.size, connection.closed ]
      puts "migrating"
    end

    stdout, stderr = capture_io do
      DevelopmentDatabase.prepare
      puts "result"
    end

    assert_equal [ [ 1, nil ] ], events
    assert connection.closed
    assert_equal "result\n", stdout
    assert_includes stderr, "migrating"
  end

  def test_prepare_does_not_migrate_an_up_to_date_database
    configure([ "sample_development", "sample_development_moto_1" ])
    migrations = 0
    stub_pending(false)
    ActiveRecord::Tasks::DatabaseTasks.define_singleton_method(:migrate_all) { migrations += 1 }

    DevelopmentDatabase.prepare

    assert_equal 0, migrations
    assert_equal [ Rails.root.join("db/migrate").to_s ], ActiveRecord::Migrator.migrations_paths
  end

  def test_prepare_migrates_when_the_database_does_not_exist
    configure([], worktree: false)
    migrations = 0
    stub_pending(ActiveRecord::NoDatabaseError)
    ActiveRecord::Tasks::DatabaseTasks.define_singleton_method(:migrate_all) { migrations += 1 }

    DevelopmentDatabase.prepare

    assert_equal 1, migrations
  end

  private

  def stub_pending(result)
    ActiveRecord::Base.connection_pool.define_singleton_method(:migration_context) do
      Object.new.tap do |context|
        context.define_singleton_method(:needs_migration?) { result.is_a?(Class) ? raise(result) : result }
      end
    end
  end

  def configure(databases, worktree: true, database: nil, success: true)
    checkout = File.join(@directory, "moto-1")
    Dir.mkdir(checkout)
    git = File.join(checkout, ".git")
    worktree ? File.write(git, "gitdir: /tmp/x") : Dir.mkdir(git)
    Settings.define_singleton_method(:root) { checkout }
    ActiveRecord::Base.configurations = {
      "development" => { "primary" => { "adapter" => "postgresql", "database" => database || Settings.development_database } },
    }
    commands = @commands
    Open3.define_singleton_method(:capture3) do |*command|
      commands << command
      [ "", "broken\n", Struct.new(:success?).new(success) ]
    end
    FakeConnection.new(databases).tap do |connection|
      PG.define_singleton_method(:connect) { |**| connection }
    end
  end
end
