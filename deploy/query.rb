require_relative "lib/require"

json = $stdout
$stdout = $stderr

begin
  json.puts JSON.pretty_generate(ReadOnlyQuery.call(ARGV.join(" ")))
rescue ReadOnlyQuery::Error => e
  warn e.message
  exit 1
end
