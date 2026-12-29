require "open3"

class DevelopmentDatabase
  class CopyError < StandardError; end

  COPY = <<~'BASH'.freeze
    set -o pipefail
    pg_dump --no-owner --no-privileges --exclude-table-data='good_job*' "$1" |
      psql --no-psqlrc --quiet --output /dev/null --set ON_ERROR_STOP=1 "$2"
  BASH

  class << self
    def prepare
      output = $stdout
      $stdout = $stderr
      synchronize do |connection|
        copy_missing(connection)
        ActiveRecord::Tasks::DatabaseTasks.migrate_all if pending?
      end
    ensure
      $stdout = output
    end

    def copy
      synchronize { |connection| copy_missing(connection) }
    end

    private

    def synchronize
      connection = PG.connect(dbname: "postgres")
      connection.exec_params("SELECT pg_advisory_lock(hashtext($1))", [ configured ])
      yield connection
    ensure
      connection&.close
    end

    def pending?
      ActiveRecord::Migrator.migrations_paths = ActiveRecord::Tasks::DatabaseTasks.migrations_paths
      ActiveRecord::Base.connection_pool.migration_context.needs_migration?
    rescue ActiveRecord::NoDatabaseError
      true
    end

    def copy_missing(connection)
      source = Settings.main_development_database
      target = Settings.development_database
      return if target == source || target != configured

      databases = connection.exec("SELECT datname FROM pg_database").column_values(0)
      return if databases.include?(target) || databases.exclude?(source)

      copy_database(connection, source, target)
    end

    def configured
      ActiveRecord::Base.configurations.configs_for(env_name: "development", name: "primary").database
    end

    def copy_database(connection, source, target)
      partial = Settings.partial_database(target)
      warn "Copying #{source} to #{target}"
      connection.exec("SET client_min_messages TO warning")
      connection.exec("DROP DATABASE IF EXISTS #{PG::Connection.quote_ident(partial)}")
      connection.exec("CREATE DATABASE #{PG::Connection.quote_ident(partial)}")
      _stdout, stderr, status = Open3.capture3("bash", "-c", COPY, "bash", source, partial)
      raise CopyError, "Could not copy #{source} to #{target}: #{stderr.strip}" unless status.success?

      connection.exec("ALTER DATABASE #{PG::Connection.quote_ident(partial)} RENAME TO #{PG::Connection.quote_ident(target)}")
    end
  end
end
