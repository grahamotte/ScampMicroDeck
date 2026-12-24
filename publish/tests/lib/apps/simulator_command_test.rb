require_relative "../../test_helper"

class AppsSimulatorCommandTest < Minitest::Test
  def test_parses_commands
    {
      "activate" => { action: "activate" },
      "drag|1|2.5|3|4" => { action: "drag", from: [ 1.0, 2.5 ], to: [ 3.0, 4.0 ] },
      "fold|closed" => { action: "fold", degrees: 0.0 },
      "fold|half" => { action: "fold", degrees: 110.0 },
      "fold|open" => { action: "fold", degrees: 180.0 },
      "fold|45" => { action: "fold", degrees: 45.0 },
      "home" => { action: "home" },
      "launch" => { action: "launch", arguments: [] },
      "launch|-theme|two words" => { action: "launch", arguments: [ "-theme", "two words" ] },
      "press|Start|1.5" => { action: "press", label: "Start", seconds: 1.5 },
      "press|10|20|1" => { action: "press", from: [ 10.0, 20.0 ], seconds: 1.0 },
      "remote|select" => { action: "remote", button: "select" },
      "rotate|landscape-left" => { action: "rotate", orientation: "landscape-left" },
      "snap|/tmp/app.png" => { action: "snap", path: "/tmp/app.png" },
      "swipe|up" => { action: "swipe", direction: "up" },
      "swipe|left|List" => { action: "swipe", direction: "left", label: "List" },
      "tap|DEEP, 50 MIN" => { action: "tap", label: "DEEP, 50 MIN" },
      "tap|50" => { action: "tap", label: "50" },
      "tap|10|20" => { action: "tap", from: [ 10.0, 20.0 ] },
      "tree" => { action: "tree" },
      "type|a|b" => { action: "type", text: "a|b" },
      "wait|Done" => { action: "wait", label: "Done", seconds: 30.0 },
      "wait|Done|5" => { action: "wait", label: "Done", seconds: 5.0 },
    }.each { |command, parsed| assert_equal parsed, Apps::SimulatorCommand.parse(command), command }
  end

  def test_rejects_invalid_arguments_with_usage
    [
      "activate|now",
      "drag|1|2|3",
      "drag|1|2|3|x",
      "fold",
      "fold|181",
      "fold|-1",
      "fold|ajar",
      "press|Start",
      "press|Start|long",
      "remote|enter",
      "rotate|sideways",
      "snap",
      "snap|app.png",
      "swipe|diagonal",
      "swipe|up|List|extra",
      "tap",
      "tap|",
      "tap|1|x",
      "type",
      "type|",
      "wait",
      "wait|Done|soon",
    ].each do |command|
      error = assert_raises(RuntimeError, command) { Apps::SimulatorCommand.parse(command) }

      assert_equal "Invalid command #{command}. Usage: #{Apps::SimulatorCommand::USAGE.fetch(command.split("|").first)}", error.message
    end
  end

  def test_lists_commands_when_unknown
    [ "pinch|2", "" ].each do |command|
      error = assert_raises(RuntimeError) { Apps::SimulatorCommand.parse(command) }

      assert_includes error.message, "Unknown command #{command}"
      Apps::SimulatorCommand::USAGE.each_value { |usage| assert_includes error.message, usage }
    end
  end
end
