import Foundation
import Network

/// Host and port of a light's HTTP server.
struct Address: Hashable {
    static let defaultPort: UInt16 = 9123
    var host: String
    var port = defaultPort

    var text: String { port == Self.defaultPort ? host : "\(host):\(port)" }
}

extension Address {
    /// Parses "192.168.0.199", "elgato-key-light.local" or "host:port".
    init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard let host = parts.first, !host.isEmpty, parts.count <= 2,
              host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { return nil }
        self.host = String(host)
        if parts.count == 2 {
            guard let port = UInt16(parts[1]), port > 0 else { return nil }
            self.port = port
        }
    }
}

/// Finds Elgato lights with Bonjour.
final class Discovery {
    private var browser: NWBrowser?
    private let service: String
    private let onFound: ([NWEndpoint]) -> Void
    private let onBlocked: (Bool) -> Void

    init(service: String = "_elg._tcp", onFound: @escaping ([NWEndpoint]) -> Void, onBlocked: @escaping (Bool) -> Void) {
        self.service = service
        self.onFound = onFound
        self.onBlocked = onBlocked
        start()
    }

    func start() {
        browser?.cancel()
        let browser = NWBrowser(for: .bonjour(type: service, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.onFound(results.map(\.endpoint))
        }
        browser.stateUpdateHandler = { [weak self] state in
            switch state {
            case .waiting: self?.onBlocked(true) // Local Network permission is off
            case .ready: self?.onBlocked(false)
            case .failed: DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self?.start() }
            default: break
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    /// Guards a continuation. Only touched on the main queue.
    private final class Once: @unchecked Sendable { var done = false }

    /// Turns a Bonjour result into an IPv4 address by briefly connecting to it.
    static func resolve(_ endpoint: NWEndpoint) async -> Address? {
        let parameters = NWParameters.tcp
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: endpoint, using: parameters)
        defer { connection.cancel() }
        return await withCheckedContinuation { continuation in
            let once = Once()
            @Sendable func finish(_ address: Address?) {
                guard !once.done else { return }
                once.done = true
                continuation.resume(returning: address)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard case .hostPort(.ipv4(let ip), let port) = connection.currentPath?.remoteEndpoint else { return finish(nil) }
                    let host = "\(ip)".split(separator: "%")[0] // drop the "%en0" scope
                    finish(Address(host: String(host), port: port.rawValue))
                case .failed, .cancelled: finish(nil)
                default: break
                }
            }
            connection.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { finish(nil) }
        }
    }
}
