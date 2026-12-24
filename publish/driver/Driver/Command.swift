import CoreGraphics
import Foundation

struct Command: Decodable {
    let action: String
    let label: String?
    let text: String?
    let direction: String?
    let button: String?
    let orientation: String?
    let arguments: [String]?
    let seconds: Double?
    let degrees: Double?
    let from: [Double]?
    let to: [Double]?
    let bundleIdentifier: String
}

struct Reply {
    var text = ""
    var succeeded = true
}

struct Failure: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}
