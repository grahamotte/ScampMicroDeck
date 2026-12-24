require "csv"
require "json"

class ReadOnlyQuery
  class Error < RuntimeError; end

  READ_ONLY = /\A\s*(select|with|show|explain|table|values)\b/i
  ROWS = /\A\s*(select|with|table|values)\b/i

  class << self
    def call(query)
      query = query.to_s.strip
      raise Error, "Usage: mise query:production \"select count(*) from table_name\"" if query.blank?
      raise Error, "Only read-only query forms are allowed: SELECT, WITH, SHOW, EXPLAIN, TABLE, VALUES" unless READ_ONLY.match?(query)

      rows = ROWS.match?(query)
      sql = rows ? "SELECT COALESCE(json_agg(q), '[]') FROM (\n#{query.sub(/;\s*\z/, "")}\n) q" : query

      output = begin
        Cmd.ssh(
          [
            "PGCLIENTENCODING=UTF8",
            "PGOPTIONS='-c default_transaction_read_only=on -c client_min_messages=error'",
            "psql",
            "-X",
            "-v ON_ERROR_STOP=1",
            "-P pager=off",
            rows ? "-A -t" : "--csv",
            "-U ?",
            "-d ?",
            "-c ?",
          ].join(" "),
          Constants.deploy_user,
          Constants.db_name,
          sql,
          quiet: true,
        )
      rescue Cmd::SshError => e
        raise Error, e.output.present? ? e.output : e.message
      end

      rows ? JSON.parse(output) : CSV.parse(output, headers: true).map(&:to_h)
    end
  end
end
