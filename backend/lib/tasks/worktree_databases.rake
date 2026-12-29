namespace :db do
  desc "Drop test and development databases left by removed worktrees"
  task prune: :load_config do
    checkouts = `git -C #{Settings.root.shellescape} worktree list --porcelain`
      .lines
      .select { |x| x.start_with?("worktree ") }
      .map { |x| x.delete_prefix("worktree ").chomp }
    next if checkouts.blank?

    config = ActiveRecord::Base.configurations.configs_for(env_name: "test", name: "primary")
    ActiveRecord::Base.establish_connection(config.configuration_hash.merge(database: "postgres"))
    connection = ActiveRecord::Base.lease_connection
    databases = connection.select_values("SELECT datname FROM pg_database")
    Settings.stale_databases(databases, checkouts).each do |name|
      puts "Dropping #{name}"
      connection.execute("DROP DATABASE IF EXISTS #{connection.quote_table_name(name)} WITH (FORCE)")
    end
  end

  if Rails.env.development?
    task copy_development: :load_config do
      DevelopmentDatabase.copy
    end

    task migrate: :copy_development
    task prepare: :copy_development
  end
end
