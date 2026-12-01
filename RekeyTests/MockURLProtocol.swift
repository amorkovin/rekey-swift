import Foundation

/// Intercepts all requests of sessions built with `MockURLProtocol.session`. Never touches the network.
/// The handler is global, so suites using it must be `.serialized`.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status: Int = 200
        var body = Data()
        var error: URLError?
        var delay: TimeInterval = 0

        static func json(_ object: Any, status: Int = 200) -> Reply {
            Reply(status: status, body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data())
        }
        static func raw(_ string: String, status: Int) -> Reply { Reply(status: status, body: Data(string.utf8)) }
        static func failure(_ code: URLError.Code) -> Reply { Reply(error: URLError(code)) }
    }

    nonisolated(unsafe) private static var handler: ((URLRequest) -> Reply)?
    nonisolated(unsafe) private static var captured: [URLRequest] = []
    private static let lock = NSLock()

    static var requests: [URLRequest] { lock.withLock { captured } }

    static func session(_ handler: @escaping (URLRequest) -> Reply) -> URLSession {
        lock.withLock {
            self.handler = handler
            captured = []
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    static func session(reply: Reply) -> URLSession { session { _ in reply } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var request = self.request
        if request.httpBody == nil, let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            stream.close()
            request.httpBody = data
        }
        let seen = request
        let handler = Self.lock.withLock { () -> ((URLRequest) -> Reply)? in
            Self.captured.append(seen)
            return Self.handler
        }
        let reply = handler?(seen) ?? Reply(error: URLError(.badServerResponse))
        let deliver: @Sendable () -> Void = { [self] in
            if let error = reply.error {
                client?.urlProtocol(self, didFailWithError: error)
                return
            }
            let response = HTTPURLResponse(url: seen.url!, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.body)
            client?.urlProtocolDidFinishLoading(self)
        }
        if reply.delay > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + reply.delay, execute: deliver)
        } else {
            deliver()
        }
    }

    override func stopLoading() {}
}
