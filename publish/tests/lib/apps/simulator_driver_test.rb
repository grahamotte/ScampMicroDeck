require_relative "../../test_helper"

class AppsSimulatorDriverTest < Minitest::Test
  PHONE = "00000000-0000-0000-0000-000000000000"
  DUO = "11111111-1111-1111-1111-111111111111"
  OLD_DUO = "22222222-2222-2222-2222-222222222222"
  WATCH = "33333333-3333-3333-3333-333333333333"
  TV = "44444444-4444-4444-4444-444444444444"

  def test_boots_the_newest_matching_simulator_and_launches_the_app
    stub_commands

    output, = capture_io { Apps::SimulatorDriver.start("duo") }

    app_build, driver_build = commands("xcodebuild").first(2)
    assert_includes app_build, "-quiet"
    assert_includes app_build, "PRODUCT_BUNDLE_IDENTIFIER=org.example.app"
    assert_includes driver_build, "build-for-testing"
    assert_includes driver_build, "generic/platform=iOS Simulator"
    background = @commands.find { |command| command.include?("nohup") }
    assert background.start_with?("TEST_RUNNER_DRIVER_PORT=#{session.fetch(:port)} nohup sh -c ")
    assert background.end_with?("&")
    script = Shellwords.split(Shellwords.split(background).fetch(4)).fetch(7).delete_suffix(";")
    assert script.start_with?("xcrun simctl boot #{DUO} && { xcrun simctl bootstatus #{DUO} -b && xcodebuild test-without-building ")
    assert script.end_with?("id\\=#{DUO}; xcrun simctl shutdown #{DUO}; }")
    assert_equal [ "ping", "launch" ], requests.map { |request| request.fetch(:action) }
    assert_equal "org.example.app", requests.last.fetch(:bundleIdentifier)
    app_path = File.join(Apps.tmp_root, "simulate", "ios", "Build", "Products", "Debug-iphonesimulator", "App.app")
    assert_includes @commands, Shellwords.join([ "xcrun", "simctl", "install", DUO, app_path ])
    assert_equal({ udid: DUO, bundleIdentifier: "org.example.app" }, session.except(:port))
    assert_includes output, "Driving iPhone Duo (#{DUO})"
  end

  def test_resolves_aliases_and_exact_names
    { "phone" => "55555555-5555-5555-5555-555555555555", "iPhone 18 Pro" => PHONE, "iphone duo" => DUO }.each do |name, udid|
      FileUtils.rm_rf(Apps.tmp_root)
      stub_commands

      capture_io { Apps::SimulatorDriver.start(name) }

      assert_equal udid, session.fetch(:udid), name
    end
  end

  def test_rejects_unknown_simulators
    stub_commands

    [ "zune", "Watch" ].each do |name|
      error = assert_raises(RuntimeError) { Apps::SimulatorDriver.start(name) }

      assert_equal "No available #{name} simulator found. Choose iPhone 18 Pro Max, iPhone 18 Pro, iPhone Duo, Apple TV 4K (4th generation)", error.message
    end
  end

  def test_rejects_simulators_without_an_app_target
    stub_commands

    error = assert_raises(RuntimeError) { Apps::SimulatorDriver.start("Apple TV") }

    assert_equal "config.json has no TV_OS app target for Apple TV 4K (4th generation)", error.message
    assert_empty commands("xcodebuild")
  end

  def test_refuses_to_start_beside_another_simulator
    stub_commands(devices: devices.sub("(#{PHONE}) (Shutdown)", "(#{PHONE}) (Booted)"))

    error = assert_raises(RuntimeError) { Apps::SimulatorDriver.start("duo") }

    assert_includes error.message, "Only one simulator may run at a time, and iPhone 18 Pro (#{PHONE}) is running"
    assert_empty commands("xcodebuild")
  end

  def test_refuses_to_start_beside_another_worktree
    stub_commands(failing: "lockf -k -t 0")

    error = assert_raises(RuntimeError) { Apps::SimulatorDriver.start("duo") }

    assert_includes error.message, "Another worktree is driving a simulator"
    assert_empty commands("xcodebuild")
  end

  def test_rebuilds_and_relaunches_without_rebooting
    save_session(DUO)
    stub_commands

    capture_io { Apps::SimulatorDriver.start("duo") }

    assert_equal 1, commands("xcodebuild").size
    refute @commands.any? { |command| command.include?("nohup") }
    assert_equal [ "ping", "launch" ], requests.map { |request| request.fetch(:action) }
    assert_equal 20_000, session.fetch(:port)
  end

  def test_switches_simulators
    save_session(PHONE)
    stub_commands

    capture_io { Apps::SimulatorDriver.start("duo") }

    assert_equal [ "ping", "quit", "ping", "launch" ], requests.map { |request| request.fetch(:action) }
    assert_equal DUO, session.fetch(:udid)
  end

  def test_clears_a_dead_session_before_starting
    save_session(DUO)
    stub_commands(failing: ":20000")

    capture_io { Apps::SimulatorDriver.start("duo") }

    shutdown = @commands.index("xcrun simctl shutdown #{DUO}")
    boot = @commands.index { |command| command.include?("nohup") }
    assert_operator shutdown, :<, boot
    refute_equal 20_000, session.fetch(:port)
  end

  def test_stops_waiting_when_the_driver_exits
    stub_commands(failing: "curl") { |command| FileUtils.rm_f(session_path) if command.start_with?("curl") }

    error = assert_raises(RuntimeError) { Apps::SimulatorDriver.start("duo") }

    assert_equal "The simulator driver did not start. See #{File.join(Apps.tmp_root, "driver", "driver.log")}", error.message
    assert_equal 1, requests.size
    assert_includes @commands, "xcrun simctl shutdown #{DUO}"
  end

  def test_gives_up_when_the_driver_never_answers
    stub_commands(failing: "curl")

    assert_raises(RuntimeError) { Apps::SimulatorDriver.start("duo") }

    assert_equal Apps::SimulatorDriver::START_ATTEMPTS, requests.size
    assert_includes @commands, "xcrun simctl shutdown #{DUO}"
  end

  def test_drives_commands_in_order
    save_session(DUO)
    stub_commands

    Apps::SimulatorDriver.drive([ "tap|START SESSION", "fold|open", "snap|/tmp/app one.png", "wait|Done|5" ])

    assert_equal(
      [
        { action: "ping" },
        { action: "tap", label: "START SESSION" },
        { action: "fold", degrees: 180.0 },
        { action: "wait", label: "Done", seconds: 5.0 },
      ],
      requests.map { |request| request.except(:bundleIdentifier) },
    )
    snap = @commands.index("xcrun simctl io #{DUO} screenshot --display\\=3 /tmp/app\\ one.png")
    assert_operator snap, :>, @commands.index { |command| command.include?("fold") }
    assert_operator snap, :<, @commands.index { |command| command.include?("wait") }
    assert_includes @commands.last, "--max-time 125.0"
  end

  def test_snaps_devices_that_report_no_active_display
    save_session(PHONE)
    stub_commands(display: "")

    Apps::SimulatorDriver.drive([ "snap|/tmp/app.png" ])

    assert_includes @commands, "xcrun simctl io #{PHONE} screenshot /tmp/app.png"
  end

  def test_stops_at_the_first_failed_command
    save_session(DUO)
    stub_commands(failing: "Missing")

    assert_raises(RuntimeError) { Apps::SimulatorDriver.drive([ "tap|Missing", "home" ]) }

    assert_equal [ "ping", "tap" ], requests.map { |request| request.fetch(:action) }
  end

  def test_validates_every_command_before_driving
    save_session(DUO)
    stub_commands

    assert_raises(RuntimeError) { Apps::SimulatorDriver.drive([ "home", "fold|ajar" ]) }

    assert_empty @commands
  end

  def test_drive_needs_a_running_session
    stub_commands(failing: "curl")

    2.times do
      error = assert_raises(RuntimeError) { Apps::SimulatorDriver.drive([ "home" ]) }

      assert_includes error.message, "Run mise simulator:start DEVICE"
      save_session(DUO)
    end
  end

  def test_stop_quits_and_waits_for_the_simulator_to_shut_down
    save_session(DUO)
    stub_commands

    Apps::SimulatorDriver.stop

    assert_equal [ "quit" ], requests.map { |request| request.fetch(:action) }
    assert_match(/\Alockf -k -t 60 /, @commands.last)
    refute @commands.any? { |command| command.include?("simctl shutdown") }
    refute_path_exists session_path
  end

  def test_stop_shuts_down_an_unresponsive_simulator
    save_session(DUO)
    stub_commands(failing: "curl")

    Apps::SimulatorDriver.stop

    assert_includes @commands, "xcrun simctl shutdown #{DUO}"
    assert_equal [ [ "pkill", "-f", "test-without-building .*#{Regexp.escape(File.join(Apps.tmp_root, "driver", "build"))}" ] ], commands("pkill")
    refute_path_exists session_path
  end

  def test_stop_without_a_session
    stub_commands

    output, = capture_io { Apps::SimulatorDriver.stop }

    assert_includes output, "No simulator is being driven from this worktree"
    assert_empty @commands
  end

  private

  def stub_commands(failing: nil, devices: self.devices, display: "3\n")
    @commands = []
    Cmd.stubs(:local).with do |command|
      @commands << command unless @commands.last.equal?(command)
      yield command if block_given?
      raise "Command failed: #{command}" if failing.present? && command.include?(failing)

      true
    end.returns("")
    Cmd.stubs(:local).with { |command| command.start_with?("xcrun simctl list") }.returns(devices)
    Cmd.stubs(:local).with { |command| command.include?("devicectl") }.returns(display)
  end

  def commands(name) = @commands.map { |command| Shellwords.split(command) }.select { |arguments| arguments.first == name }

  def requests
    commands("curl").map { |arguments| JSON.parse(arguments.fetch(arguments.index("--data") + 1), symbolize_names: true) }
  end

  def session_path = File.join(Apps.tmp_root, "driver", "session.json")
  def session = JSON.parse(File.read(session_path), symbolize_names: true)

  def save_session(udid)
    FileUtils.mkdir_p(File.dirname(session_path))
    File.write(session_path, JSON.generate(udid:, port: 20_000, bundleIdentifier: "org.example.app"))
  end

  def devices
    <<~DEVICES
      == Devices ==
      -- iOS 27.1 --
          iPhone Duo (#{OLD_DUO}) (Shutdown)
      -- iOS 27.3 --
          iPhone 18 Pro Max (55555555-5555-5555-5555-555555555555) (Shutdown)
          iPhone 18 Pro (#{PHONE}) (Shutdown)
          iPhone Duo (#{DUO}) (Shutdown)
      -- tvOS 27.3 --
          Apple TV 4K (4th generation) (#{TV}) (Shutdown)
      -- watchOS 27.3 --
          Apple Watch Series 12 (#{WATCH}) (Shutdown)
    DEVICES
  end
end
