module Apps
  class SimulatorDriver
    PLATFORMS = { "iOS" => "IOS", "tvOS" => "TV_OS" }.freeze
    START_ATTEMPTS = 30
    START_ATTEMPT_SECONDS = 10
    REQUEST_TIMEOUT = 120
    STOP_TIMEOUT = 60

    class << self
      def start(name)
        device = device(name)
        session = running_session
        session = nil if session.present? && session.fetch(:udid) != device.fetch(:udid)
        if session.blank?
          stop if saved_session.present?
          ensure_available
        end

        target = target(device)
        derived_data_path = Simulator.derived_data_path(target)
        Simulator.build(target, derived_data_path, "-quiet")
        session ||= boot(device, target)
        Cmd.local(Shellwords.join([ "xcrun", "simctl", "install", session.fetch(:udid), Simulator.product_path(target, derived_data_path) ]))
        request(session, action: "launch", arguments: [])
        puts "Driving #{device.fetch(:name)} (#{device.fetch(:udid)}). Send commands with mise simulator:drive, and run mise simulator:stop when finished."
      end

      def drive(commands)
        commands = commands.map { |command| SimulatorCommand.parse(command) }
        session = running_session
        raise "No simulator is being driven from this worktree. Run mise simulator:start DEVICE" if session.blank?

        commands.each do |command|
          next snap(session, command.fetch(:path)) if command.fetch(:action) == "snap"

          request(session, **command)
        end
      end

      def stop
        session = saved_session
        return puts "No simulator is being driven from this worktree" if session.blank?

        begin
          request(session, action: "quit")
        rescue StandardError
          shutdown(session)
        end
        Cmd.local(Shellwords.join([ "lockf", "-k", "-t", STOP_TIMEOUT.to_s, lock_path, "true" ]))
        FileUtils.rm_f(session_path)
      end

      private

      def device(name)
        name = Simulator::ALIASES.fetch(name.to_sym, name.to_sym)
        name = Apps.targets.filter_map { |target| target.dig(:simulators, name) }.first || name.to_s
        devices = devices()
        device = devices.find { |candidate| candidate.fetch(:name).casecmp?(name) }
        device ||= devices.find { |candidate| candidate.fetch(:name).downcase.include?(name.downcase) }
        raise "No available #{name} simulator found. Choose #{devices.map { |candidate| candidate.fetch(:name) }.uniq.join(", ")}" if device.blank?

        device
      end

      def devices
        system = nil
        version = nil
        Cmd.local("xcrun simctl list devices available")
          .lines
          .filter_map do |line|
            system, version = line.match(/\A-- (\w+) ([\d.]+) --/)&.captures if line.start_with?("--")
            name, udid, state = line.match(/\A\s+(.+) \(([0-9A-F-]{36})\) \((.+?)\)/)&.captures
            { name:, udid:, state:, platform: PLATFORMS.fetch(system), version: Gem::Version.new(version) } if name.present? && PLATFORMS.key?(system)
          end
          .sort_by.with_index { |device, index| [ -device.fetch(:version).segments.first, -device.fetch(:version).segments.fetch(1, 0), index ] }
      end

      def target(device)
        Apps.targets.find { |target| target.fetch(:platform) == device.fetch(:platform) } ||
          raise("config.json has no #{device.fetch(:platform)} app target for #{device.fetch(:name)}")
      end

      def ensure_available
        begin
          Cmd.local(Shellwords.join([ "lockf", "-k", "-t", "0", lock_path, "true" ]))
        rescue StandardError
          raise "Another worktree is driving a simulator, and only one may run at a time. Try again when it stops"
        end
        booted = devices.reject { |device| device.fetch(:state) == "Shutdown" }
        return if booted.blank?

        raise "Only one simulator may run at a time, and #{booted.map { |device| "#{device.fetch(:name)} (#{device.fetch(:udid)})" }.join(", ")} is running. " \
          "Shut it down with xcrun simctl shutdown if you booted it; otherwise try again when it stops"
      end

      def boot(device, target)
        FileUtils.mkdir_p(root)
        Cmd.local(Shellwords.join([ "xcodebuild", "-quiet", "build-for-testing", *driver_arguments, "-destination", target.fetch(:simulatorDestination) ]))
        session = { udid: device.fetch(:udid), port: Random.rand(20_000..40_000), bundleIdentifier: target.fetch(:bundleIdentifier) }
        File.write(session_path, JSON.generate(session))
        udid = Shellwords.escape(session.fetch(:udid))
        run = Shellwords.join([ "xcodebuild", "test-without-building", *driver_arguments, "-destination", "id=#{session.fetch(:udid)}" ])
        script = "xcrun simctl boot #{udid} && { xcrun simctl bootstatus #{udid} -b && #{run}; xcrun simctl shutdown #{udid}; }"
        locked = "#{Shellwords.join([ "lockf", "-k", "-t", "0", lock_path, "sh", "-c", script ])}; rm -f #{Shellwords.escape(session_path)}"
        Cmd.local("TEST_RUNNER_DRIVER_PORT=#{session.fetch(:port)} nohup sh -c #{Shellwords.escape(locked)} < /dev/null > #{Shellwords.escape(log_path)} 2>&1 &")
        wait_until_ready(session)
        session
      end

      def wait_until_ready(session)
        START_ATTEMPTS.times do
          return if responds?(session, [ "--retry", START_ATTEMPT_SECONDS.to_s, "--retry-delay", "1", "--retry-connrefused" ])

          break unless File.exist?(session_path)
        end
        shutdown(session)
        raise "The simulator driver did not start. See #{log_path}"
      end

      def responds?(session, options = [])
        request(session, options, action: "ping")
        true
      rescue StandardError
        false
      end

      def driver_arguments
        [ "-project", File.join(Constants.local_root, "publish", "driver", "Driver.xcodeproj"), "-scheme", "Driver", "-derivedDataPath", File.join(root, "build") ]
      end

      def request(session, options = [], **command)
        Cmd.local(Shellwords.join([
          "curl", "-s", "--fail-with-body", "--max-time", (REQUEST_TIMEOUT + command.fetch(:seconds, 0)).to_s, *options,
          "--data", JSON.generate(**command, bundleIdentifier: session.fetch(:bundleIdentifier)), "http://127.0.0.1:#{session.fetch(:port)}",
        ]))
      end

      def snap(session, path)
        display = active_display(session)
        arguments = [ "xcrun", "simctl", "io", session.fetch(:udid), "screenshot" ]
        arguments << "--display=#{display}" if display.present?
        Cmd.local(Shellwords.join([ *arguments, path ]))
      end

      def active_display(session)
        command = Shellwords.join([ "xcrun", "devicectl", "--quiet", "device", "info", "displays", "-d", session.fetch(:udid), "--json-output", "/dev/stdout" ])
        Cmd.local("#{command} | /usr/bin/jq '.result.displays[] | select(.active) | .displayId'").strip
      end

      def shutdown(session)
        Cmd.local(Shellwords.join([ "xcrun", "simctl", "shutdown", session.fetch(:udid) ])) rescue nil
        Cmd.local(Shellwords.join([ "pkill", "-f", "test-without-building .*#{Regexp.escape(File.join(root, "build"))}" ])) rescue nil
      end

      def running_session
        session = saved_session
        session if session.present? && responds?(session)
      end

      def saved_session
        JSON.parse(File.read(session_path), symbolize_names: true) if File.exist?(session_path)
      end

      def root = File.join(Apps.tmp_root, "driver")
      def session_path = File.join(root, "session.json")
      def log_path = File.join(root, "driver.log")
      def lock_path = File.join(Dir.home, "Library", "Caches", "codemoto-simulator-driver.lock")
    end
  end
end
