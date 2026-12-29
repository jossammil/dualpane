import Foundation
import Network

/// Serves a few fixed pages on this device, so tests don't need the internet.
final class TestWebServer {
    struct Response {
        var type = "text/html; charset=utf-8"
        var headers: [String] = []
        var body: Data

        static func page(title: String, body: String) -> Response {
            Response(body: Data("""
            <!doctype html><html><head><title>\(title)</title>
            <meta name="viewport" content="width=device-width"></head>
            <body style="font: 22px sans-serif">\(body)</body></html>
            """.utf8))
        }
    }

    private let listener: NWListener
    private let responses: [String: Response]
    private let queue = DispatchQueue(label: "TestWebServer")

    init(responses: [String: Response]) throws {
        self.responses = responses
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 10) == .success else { throw URLError(.cannotConnectToHost) }
    }

    func address(_ path: String) -> String {
        "http://localhost:\(listener.port?.rawValue ?? 0)\(path)"
    }

    func stop() {
        listener.cancel()
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [responses] data, _, _, _ in
            let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let response = responses[path]
            let head = [
                "HTTP/1.1 \(response == nil ? "404 Not Found" : "200 OK")",
                "Content-Type: \(response?.type ?? "text/plain")",
                "Content-Length: \(response?.body.count ?? 0)",
                "Connection: close"
            ] + (response?.headers ?? [])
            let message = Data((head.joined(separator: "\r\n") + "\r\n\r\n").utf8) + (response?.body ?? Data())
            connection.send(content: message, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
