require_relative "../test_helper"

class ReadOnlyQueryTest < Minitest::Test
  def test_wraps_row_queries_in_json_agg_and_parses_rows
    Cmd.expects(:ssh).with(
      "PGCLIENTENCODING=UTF8 PGOPTIONS='-c default_transaction_read_only=on -c client_min_messages=error' psql -X -v ON_ERROR_STOP=1 -P pager=off -A -t -U ? -d ? -c ?",
      "deploy",
      "app_production",
      "SELECT COALESCE(json_agg(q), '[]') FROM (\nselect 1 as n\n) q",
      quiet: true,
    ).returns("[{\"n\":1}]\n")

    assert_equal [ { "n" => 1 } ], ReadOnlyQuery.call("  select 1 as n;  ")
  end

  def test_parses_csv_for_show_queries
    Cmd.expects(:ssh).with(
      "PGCLIENTENCODING=UTF8 PGOPTIONS='-c default_transaction_read_only=on -c client_min_messages=error' psql -X -v ON_ERROR_STOP=1 -P pager=off --csv -U ? -d ? -c ?",
      "deploy",
      "app_production",
      "show timezone",
      quiet: true,
    ).returns("TimeZone\nUTC\n")

    assert_equal [ { "TimeZone" => "UTC" } ], ReadOnlyQuery.call("show timezone")
  end

  def test_rejects_blank_and_writing_queries
    assert_match(/Usage/, assert_raises(ReadOnlyQuery::Error) { ReadOnlyQuery.call(" ") }.message)
    assert_match(/read-only/, assert_raises(ReadOnlyQuery::Error) { ReadOnlyQuery.call("delete from jobs") }.message)
    assert_match(/read-only/, assert_raises(ReadOnlyQuery::Error) { ReadOnlyQuery.call("selectx 1") }.message)
  end

  def test_raises_the_psql_error_output
    Cmd.expects(:ssh).raises(Cmd::SshError.new("SSH command failed", output: "ERROR:  syntax error"))

    assert_equal "ERROR:  syntax error", assert_raises(ReadOnlyQuery::Error) { ReadOnlyQuery.call("select") }.message
  end

  def test_raises_the_ssh_message_without_output
    Cmd.expects(:ssh).raises(Cmd::SshError.new("SSH command failed", output: ""))

    assert_equal "SSH command failed", assert_raises(ReadOnlyQuery::Error) { ReadOnlyQuery.call("select 1") }.message
  end
end
