require_relative "lib/require"

action, *arguments = ARGV
begin
  case action
  when "start" then Apps::SimulatorDriver.start(arguments.first)
  when "drive" then Apps::SimulatorDriver.drive(arguments)
  when "stop" then Apps::SimulatorDriver.stop
  end
rescue RuntimeError => error
  abort error.message
end
