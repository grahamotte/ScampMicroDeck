require_relative "../test_helper"

class DbRestorePatchTest < Minitest::Test
  DUMP_RESTORE = "pg_restore --clean --if-exists --no-owner --exit-on-error -d app_production /home/deploy/app_production_11111111-0000-4000-8000-000000000000_300.dump"
  SQL_RESTORE = "psql -v ON_ERROR_STOP=1 app_production < /home/deploy/app_production_00000000-0000-4000-8000-000000000000_200.sql"
  LISTING = <<~TEXT
    2026-01-01 1 other_1.sql
    2026-01-02 1 app_production_00000000-0000-4000-8000-000000000000_200.sql
    2026-01-03 1 app_production_11111111-0000-4000-8000-000000000000_300.dump
    2026-01-04 1 app_production_100.sql
    2026-01-05 1 app_production_8.partial
    2026-01-06 1 app_production_zzz;touch${IFS}pwned;_9999999999.sql
    2026-01-07 1 app_production_9999999999.sql.gz
  TEXT
  PLAIN_LISTING = <<~TEXT
    2026-01-02 1 app_production_00000000-0000-4000-8000-000000000000_200.sql
    2026-01-04 1 app_production_100.sql
  TEXT

  def test_always_restores_latest_custom_format_backup
    commands = restore_commands

    DbRestorePatch.always

    assert commands.any? { |command| command.include?("s3 cp s3://backups/app_production_11111111-0000-4000-8000-000000000000_300.dump /home/deploy/app_production_11111111-0000-4000-8000-000000000000_300.dump") }
    assert_includes commands, DUMP_RESTORE
    refute commands.any? { |command| command.start_with?("psql") }
    assert_includes commands, "sudo -u postgres psql -d app_production -c \"REASSIGN OWNED BY deploy TO app\""
    assert_includes commands, "sudo systemctl start postgresql.service"
    assert_includes commands, "rm -f /home/deploy/app_production_11111111-0000-4000-8000-000000000000_300.dump"
    assert_service_order(commands, DUMP_RESTORE)
    refute commands.any? { |command| command.include?("access") || command.include?("secret") }
  end

  def test_always_restores_latest_plain_backup_with_psql
    commands = restore_commands(listing: PLAIN_LISTING)

    DbRestorePatch.always

    assert commands.any? { |command| command.include?("s3 cp s3://backups/app_production_00000000-0000-4000-8000-000000000000_200.sql /home/deploy/app_production_00000000-0000-4000-8000-000000000000_200.sql") }
    assert_includes commands, SQL_RESTORE
    refute commands.any? { |command| command.start_with?("pg_restore") }
    assert_includes commands, "sudo -u postgres psql -d app_production -c \"REASSIGN OWNED BY deploy TO app\""
    assert_includes commands, "sudo systemctl start postgresql.service"
    assert_includes commands, "rm -f /home/deploy/app_production_00000000-0000-4000-8000-000000000000_200.sql"
    assert_service_order(commands, SQL_RESTORE)
  end

  def test_always_restarts_services_if_restore_fails
    commands = restore_commands(fail_restore: true)

    assert_raises(RuntimeError) { DbRestorePatch.always }

    refute_includes commands, "sudo systemctl start postgresql.service"
    refute_includes commands, "rm -f /home/deploy/app_production_11111111-0000-4000-8000-000000000000_300.dump"
    assert_service_order(commands)
  end

  def test_backup_keys_filters_and_sorts_by_timestamp
    Cmd.stubs(:ssh).returns(LISTING)

    assert_equal(
      [
        "app_production_100.sql",
        "app_production_00000000-0000-4000-8000-000000000000_200.sql",
        "app_production_11111111-0000-4000-8000-000000000000_300.dump",
      ],
      DbRestorePatch.send(:backup_keys),
    )
  end

  def test_backup_keys_sorts_both_name_shapes_by_timestamp
    Cmd.stubs(:ssh).returns(<<~TEXT)
      2026-01-01 1 app_production_ffffffff-0000-4000-8000-000000000000_1700000100.sql
      2026-01-02 1 app_production_1700000300.sql
      2026-01-03 1 app_production_00000000-0000-4000-8000-000000000000_1700000200.dump
      2026-01-04 1 app_production_1700000000.sql
    TEXT

    assert_equal [
      "app_production_1700000000.sql",
      "app_production_ffffffff-0000-4000-8000-000000000000_1700000100.sql",
      "app_production_00000000-0000-4000-8000-000000000000_1700000200.dump",
      "app_production_1700000300.sql",
    ], DbRestorePatch.send(:backup_keys)
  end

  def test_backup_keys_rejects_unexpected_names
    Cmd.stubs(:ssh).returns(<<~TEXT)
      2026-01-01 1 app_production_zzz;touch${IFS}pwned;_9999999999.sql
      2026-01-01 1 app_production_zzz;touch${IFS}pwned;_9999999999.dump
      2026-01-02 1 app_production_9999999999.sql.gz
      2026-01-02 1 app_production_9999999999.dump.gz
      2026-01-03 1 app_production_ZZZZZZZZ-0000-4000-8000-000000000000_9999999999.sql
      2026-01-03 1 app_production_ZZZZZZZZ-0000-4000-8000-000000000000_9999999999.dump
      2026-01-04 1 app_production_staging_9999999999.sql
      2026-01-04 1 app_production_staging_9999999999.dump
      2026-01-05 1 app_production_2.sql
      2026-01-06 1 app_production_3.dump
      PRE app_production_9999999999.sql/
      PRE app_production_9999999999.dump/
    TEXT

    assert_equal [ "app_production_2.sql", "app_production_3.dump" ], DbRestorePatch.send(:backup_keys)
  end

  def test_always_restores_newest_job_backup
    commands = restore_commands(listing: <<~TEXT)
      2026-01-01 1 app_production_1700000000.sql
      2026-01-02 1 app_production_0aaaaaaa-0000-4000-8000-000000000000_1700000200.sql
      2026-01-03 1 app_production_faaaaaaa-0000-4000-8000-000000000000_1700000100.dump
    TEXT

    DbRestorePatch.always

    key = "app_production_0aaaaaaa-0000-4000-8000-000000000000_1700000200.sql"
    assert commands.any? { |command| command.include?("s3 cp s3://backups/#{key} /home/deploy/#{key}") }
    assert_includes commands, "psql -v ON_ERROR_STOP=1 app_production < /home/deploy/#{key}"
    assert_includes commands, "rm -f /home/deploy/#{key}"
  end

  def test_always_raises_without_valid_backup
    Cmd.expects(:ssh).with("which aws").returns("/usr/bin/aws")
    Cmd.expects(:ssh).with(includes("s3 ls"), stdin: "access\nsecret\n").returns("2026-01-01 1 app_production_x;id;_1.sql\n")
    Cmd.expects(:ssh).with(includes("s3 cp")).never
    Cmd.expects(:ssh).with(regexp_matches(/systemctl/)).never

    error = assert_raises(RuntimeError) { DbRestorePatch.always }
    assert_equal "No valid app_production backup found in backups", error.message
  end

  private

  def restore_commands(fail_restore: false, listing: LISTING)
    commands = []
    Cmd.stubs(:ssh).with do |command, *|
      raise "restore failed" if fail_restore && command.start_with?("pg_restore", "psql -v")

      commands << command
      command != "which aws" && !command.include?("s3 ls") && !command.start_with?("systemctl show")
    end.returns("")
    Cmd.expects(:ssh).with("which aws").returns("/usr/bin/aws")
    Cmd.expects(:ssh).with(includes("s3 ls"), stdin: "access\nsecret\n").returns(listing)
    Cmd.expects(:ssh).with(regexp_matches(/\Asystemctl show/)).at_least_once
      .returns("LoadState=loaded\nActiveState=active\nFreezerState=running\n")
    commands
  end

  def assert_service_order(commands, restore = nil)
    stop_job = commands.index("sudo systemctl stop job.service")
    stop_api = commands.index("sudo systemctl stop api.service")
    start_job = commands.index("sudo systemctl start job.service")
    start_api = commands.index("sudo systemctl start api.service")
    restored = commands.index(restore) if restore.present?

    refute_nil stop_job
    refute_nil stop_api
    refute_nil start_job
    refute_nil start_api
    assert stop_job < stop_api
    assert stop_api < start_job
    assert start_job < start_api
    return if restore.blank?

    refute_nil restored
    assert stop_api < restored
    assert restored < start_job
  end
end
