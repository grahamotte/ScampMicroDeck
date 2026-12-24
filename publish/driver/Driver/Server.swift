import Foundation
import Network

struct Server {
    let connections: AsyncStream<NWConnection>
    private let listener: NWListener
    private let continuation: AsyncStream<NWConnection>.Continuation

    init(port: UInt16) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        let listener = try NWListener(using: parameters)
        let (connections, continuation) = AsyncStream.makeStream(of: NWConnection.self)
        listener.newConnectionHandler = { continuation.yield($0) }
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                print("Driver listener failed: \(error)")
                continuation.finish()
            }
        }
        listener.start(queue: .global())
        self.listener = listener
        self.connections = connections
        self.continuation = continuation
    }

    func stop() {
        listener.cancel()
        continuation.finish()
    }

    static func body(of connection: NWConnection) async throws -> Data {
        connection.start(queue: .global())
        var data = Data()
        while true {
            data.append(try await receive(from: connection))
            guard let head = data.range(of: Data("\r\n\r\n".utf8)) else { continue }
            let length = String(decoding: data[..<head.lowerBound], as: UTF8.self)
                .lowercased()
                .components(separatedBy: "\r\n")
                .first { $0.hasPrefix("content-length:") }
                .flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
            let body = data[head.upperBound...]
            if body.count >= length { return Data(body.prefix(length)) }
        }
    }

    static func send(_ reply: Reply, to connection: NWConnection) async throws {
        let body = Data(reply.text.utf8)
        let head = "HTTP/1.1 \(reply.succeeded ? "200 OK" : "422 Unprocessable Content")\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: Data(head.utf8) + body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    private static func receive(from connection: NWConnection) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, error in
                if let data { continuation.resume(returning: data) } else { continuation.resume(throwing: error ?? Failure("connection closed")) }
            }
        }
    }
}
