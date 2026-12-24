module Apps
  class SimulatorCommand
    USAGE = {
      "activate" => "activate",
      "drag" => "drag|X1|Y1|X2|Y2",
      "fold" => "fold|closed, half, open, or DEGREES from 0 to 180",
      "home" => "home",
      "launch" => "launch|ARGUMENT|...",
      "press" => "press|LABEL|SECONDS or press|X|Y|SECONDS",
      "remote" => "remote|up, down, left, right, select, menu, home, or play",
      "rotate" => "rotate|portrait, upside-down, landscape-left, or landscape-right",
      "snap" => "snap|/ABSOLUTE/PATH.png",
      "swipe" => "swipe|up, down, left, or right|LABEL (LABEL is optional)",
      "tap" => "tap|LABEL or tap|X|Y",
      "tree" => "tree",
      "type" => "type|TEXT",
      "wait" => "wait|LABEL|SECONDS (SECONDS defaults to 30)",
    }.freeze
    FOLDS = { "closed" => 0.0, "half" => 110.0, "open" => 180.0 }.freeze
    DIRECTIONS = [ "up", "down", "left", "right" ].freeze
    BUTTONS = [ *DIRECTIONS, "select", "menu", "home", "play" ].freeze
    ORIENTATIONS = [ "portrait", "upside-down", "landscape-left", "landscape-right" ].freeze

    class << self
      def parse(command)
        action, *arguments = command.split("|", -1)
        raise "Unknown command #{command}. Commands: #{USAGE.values.join("; ")}" unless USAGE.key?(action)

        details = details(action, arguments)
        raise "Invalid command #{command}. Usage: #{USAGE.fetch(action)}" if details.nil?

        { action:, **details }
      end

      private

      def details(action, arguments)
        case action
        when "launch" then { arguments: }
        when "type" then { text: arguments.join("|") } if arguments.any?(&:present?)
        when "tap" then target(arguments)
        when "press" then press(arguments)
        when "drag" then drag(arguments)
        when "swipe" then swipe(arguments)
        when "wait" then wait(arguments)
        when "fold" then fold(arguments)
        when "remote" then choice(:button, BUTTONS, arguments)
        when "rotate" then choice(:orientation, ORIENTATIONS, arguments)
        when "snap" then { path: arguments.first } if arguments.one? && arguments.first.start_with?("/")
        else {} if arguments.blank?
        end
      end

      def target(arguments)
        return { label: arguments.first } if arguments.one? && arguments.first.present?

        point = numbers(arguments)
        { from: point } if point&.size == 2
      end

      def press(arguments)
        seconds = number(arguments.last)
        target = target(arguments[0...-1])
        { **target, seconds: } if target.present? && seconds.present?
      end

      def drag(arguments)
        points = numbers(arguments)
        { from: points.first(2), to: points.last(2) } if points&.size == 4
      end

      def swipe(arguments)
        direction, label, *rest = arguments
        { direction:, label: (label if label.present?) }.compact if DIRECTIONS.include?(direction) && rest.blank?
      end

      def wait(arguments)
        label, seconds, *rest = arguments
        seconds = seconds.nil? ? 30.0 : number(seconds)
        { label:, seconds: } if label.present? && seconds.present? && rest.blank?
      end

      def fold(arguments)
        degrees = FOLDS.fetch(arguments.first) { number(arguments.first) }
        { degrees: } if arguments.one? && degrees.present? && degrees <= 180
      end

      def choice(key, choices, arguments)
        { key => arguments.first } if arguments.one? && choices.include?(arguments.first)
      end

      def numbers(values)
        values.map { |value| number(value) }.then { |numbers| numbers unless numbers.include?(nil) }
      end

      def number(value) = Float(value, exception: false)&.then { |number| number if number >= 0 }
    end
  end
end
