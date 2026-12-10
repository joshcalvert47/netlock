import Foundation
import Network

/// Resolves a query over encrypted DNS (DoH) at the filtering resolver, with a
/// plain-DNS retry to the same resolver when HTTPS fails. The retry carries an
/// IP literal, so it never needs a lookup of its own — which would otherwise
/// come straight back to this tunnel.
final class DNSUpstream {
    private let endpoint: URL
    private let fallbackAddress: String
    private let session: URLSession

    init(endpoint: URL, fallbackAddress: String) {
        self.endpoint = endpoint
        self.fallbackAddress = fallbackAddress

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 6
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration)
    }

    func cancel() {
        session.invalidateAndCancel()
    }

    /// The response bytes for `query`, or nil when every route to the resolver
    /// failed (the caller turns that into SERVFAIL).
    func resolve(_ query: Data) async -> Data? {
        if let response = try? await overHTTPS(query) {
            return response
        }
        return await overUDP(query)
    }

    private func overHTTPS(_ query: Data) async throws -> Data {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = query
        request.setValue("application/dns-message", forHTTPHeaderField: "Content-Type")
        request.setValue("application/dns-message", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              data.count > DNSWireHeaderSize
        else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private func overUDP(_ query: Data) async -> Data? {
        let connection = NWConnection(
            host: NWEndpoint.Host(fallbackAddress),
            port: 53,
            using: .udp
        )

        return await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            let once = Once { data in
                connection.cancel()
                continuation.resume(returning: data)
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: query, completion: .contentProcessed { error in
                        guard error == nil else {
                            once.call(nil)
                            return
                        }
                        connection.receive(
                            minimumIncompleteLength: 1,
                            maximumLength: 4096
                        ) { data, _, _, error in
                            once.call(error == nil ? data : nil)
                        }
                    })
                case .failed, .cancelled:
                    once.call(nil)
                default:
                    break
                }
            }

            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                once.call(nil)
            }
        }
    }

    private let DNSWireHeaderSize = 12
}

/// Runs its body exactly once, whichever callback gets there first.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var action: ((Data?) -> Void)?

    init(_ action: @escaping (Data?) -> Void) {
        self.action = action
    }

    func call(_ data: Data?) {
        lock.lock()
        let work = action
        action = nil
        lock.unlock()
        work?(data)
    }
}
