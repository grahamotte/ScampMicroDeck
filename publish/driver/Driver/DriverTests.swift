import Network
import XCTest

final class DriverTests: XCTestCase {
    private static let idleLimit = Duration.seconds(900)
    private var issue: String?
    private var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func record(_ issue: XCTIssue) {
        self.issue = issue.compactDescription.components(separatedBy: "\n")[0]
    }

    @MainActor
    func testDrive() async throws {
        continueAfterFailure = true
        skipAnimationWaits()
        let server = try Server(port: UInt16(ProcessInfo.processInfo.environment["DRIVER_PORT"]!)!)
        var idle = stopWhenIdle(server)
        for await connection in server.connections {
            idle.cancel()
            do {
                let command = try JSONDecoder().decode(Command.self, from: try await Server.body(of: connection))
                let reply = await reply(to: command)
                try await Server.send(reply, to: connection)
                if command.action == "quit" { server.stop() }
            } catch {
                print("Driver connection failed: \(error)")
                connection.cancel()
            }
            idle = stopWhenIdle(server)
        }
        idle.cancel()
    }

    private func skipAnimationWaits() {
        let skip: @convention(block) (AnyObject) -> Bool = { _ in true }
        for name in ["shouldSkipPreEventQuiescence", "shouldSkipPostEventQuiescence"] {
            guard let method = class_getInstanceMethod(NSClassFromString("XCUIApplicationProcess"), NSSelectorFromString(name)) else { continue }
            method_setImplementation(method, imp_implementationWithBlock(skip))
        }
    }

    private func stopWhenIdle(_ server: Server) -> Task<Void, Error> {
        Task {
            try await Task.sleep(for: Self.idleLimit)
            server.stop()
        }
    }

    @MainActor
    private func reply(to command: Command) async -> Reply {
        issue = nil
        var reply = Reply()
        do {
            app = XCUIApplication(bundleIdentifier: command.bundleIdentifier)
            reply.text = try await run(command) ?? ""
        } catch {
            reply = Reply(text: error.localizedDescription, succeeded: false)
        }
        if let issue { reply = Reply(text: issue, succeeded: false) }
        return reply
    }

    @MainActor
    private func run(_ command: Command) async throws -> String? {
        switch command.action {
        case "quit", "ping":
            return nil
        case "tree":
            return app!.debugDescription.components(separatedBy: "\nPath to element:")[0]
        case "wait":
            _ = try element(command.label!, timeout: command.seconds!)
            return nil
        case "launch":
            app.launchArguments = command.arguments ?? []
            app.launch()
        case "activate":
            app.activate()
        case "type":
            app.typeText(command.text!)
        default:
            try runDevice(command)
        }
        try await Task.sleep(for: .seconds(1))
        return nil
    }

    #if os(tvOS)
    @MainActor
    private func runDevice(_ command: Command) throws {
        guard command.action == "remote" else { throw Failure("\(command.action) is not available on Apple TV; use remote") }
        let buttons: [String: XCUIRemote.Button] = ["up": .up, "down": .down, "left": .left, "right": .right, "select": .select, "menu": .menu, "home": .home, "play": .playPause]
        XCUIRemote.shared.press(buttons[command.button!]!)
    }
    #else
    @MainActor
    private func runDevice(_ command: Command) throws {
        switch command.action {
        case "tap":
            if let point = command.from { coordinate(point).tap() } else { try hittable(command.label!).tap() }
        case "press":
            if let point = command.from { coordinate(point).press(forDuration: command.seconds!) } else { try hittable(command.label!).press(forDuration: command.seconds!) }
        case "drag":
            coordinate(command.from!).press(forDuration: 0.1, thenDragTo: coordinate(command.to!))
        case "swipe":
            let target = try command.label.map { try hittable($0) } ?? app!
            switch command.direction! {
            case "up": target.swipeUp()
            case "down": target.swipeDown()
            case "left": target.swipeLeft()
            default: target.swipeRight()
            }
        case "fold":
            guard let hinge = XCUIDevice.shared.hinge else { throw Failure("this device does not fold; start the iPhone Duo") }
            hinge.angle = command.degrees! * .pi / 180
        case "rotate":
            let orientations: [String: UIDeviceOrientation] = ["portrait": .portrait, "upside-down": .portraitUpsideDown, "landscape-left": .landscapeLeft, "landscape-right": .landscapeRight]
            XCUIDevice.shared.orientation = orientations[command.orientation!]!
        case "home":
            springboard.activate()
        default:
            throw Failure("\(command.action) is only available on Apple TV")
        }
    }

    @MainActor
    private func coordinate(_ point: [Double]) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point[0], dy: point[1]))
    }

    @MainActor
    private func hittable(_ label: String) throws -> XCUIElement {
        let query = try element(label, timeout: 5)
        guard let match = query.allElementsBoundByIndex.first(where: \.isHittable) else { throw Failure("\(label) is on screen but cannot be tapped; scroll to it or dismiss what covers it") }
        return match
    }
    #endif

    @MainActor
    private func element(_ label: String, timeout: Double) throws -> XCUIElementQuery {
        let predicate = NSPredicate(format: "label == %@ OR identifier == %@", label, label)
        let system = springboard.descendants(matching: .any).matching(predicate)
        let query = app.descendants(matching: .any).matching(predicate)
        if query.firstMatch.waitForExistence(timeout: timeout) { return query }
        if system.firstMatch.exists { return system }
        throw Failure("nothing labeled \(label) appeared within \(timeout) seconds; run tree to list the labels")
    }
}
