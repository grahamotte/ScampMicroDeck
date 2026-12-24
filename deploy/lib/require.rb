require "bundler/setup"
Bundler.require(:default)

$root_dir = File.dirname(__FILE__).then { |x| File.dirname(x) }

require_relative "core_extensions"
require_relative "constants"
require_relative "subdomains"
require_relative "req"
require_relative "cmd"
require_relative "instance"
require_relative "journal"
require_relative "cloudflare"
require_relative "sources/website"
require_relative "sources/frontend"
require_relative "sources/backend"
require_relative "sources/port"
File
  .join($root_dir, "lib")
  .then { |x| Dir.glob(File.join(x, "**/*.rb")) }
  .reject { |x| x == __FILE__ }
  .sort
  .each { |x| require x }

require_relative "../patches/base_patch"
File
  .join($root_dir, "patches")
  .then { |x| Dir.glob(File.join(x, "**/*.rb")) }
  .reject { |x| x.end_with?("base_patch.rb") }
  .sort
  .each { |x| require x }

require_relative "../project"
