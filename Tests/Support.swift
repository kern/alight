import Foundation

@MainActor var failures = 0

@MainActor func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok    \(name)" : "FAIL  \(name)")
    if !condition { failures += 1 }
}

/// Waits for something that happens in the background.
@MainActor func eventually(_ condition: () async throws -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(10)
    while Date() < deadline {
        if (try? await condition()) == true { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return false
}

/// Runs scripts/mock-light.py on a free port.
@MainActor final class MockLight {
    /// Not the real type, so a running copy of Alight doesn't pick up the pretend light.
    static let service = "_alight-test._tcp"

    let name = "Test Light \(ProcessInfo.processInfo.processIdentifier)"
    let address: Address
    private let process = Process()

    init() throws {
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "scripts/mock-light.py", "0", name, "--service", Self.service]
        process.standardOutput = output
        try process.run()
        let line = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        guard let port = line.split(whereSeparator: \.isWhitespace).last.flatMap({ UInt16($0) }) else {
            throw URLError(.cannotConnectToHost)
        }
        address = Address(host: "127.0.0.1", port: port)
    }

    func stop() {
        process.terminate()
        process.waitUntilExit()
    }

    struct State {
        var light: [String: Double]
        var changes: [[String: Double]]
        var identified: Int
    }

    func state() async throws -> State {
        let json = try await send(nil)
        return State(light: (json["lights"] as? [[String: Double]])?.first ?? [:],
                     changes: json["changes"] as? [[String: Double]] ?? [],
                     identified: json["identified"] as? Int ?? 0)
    }

    func set(_ settings: [String: Any]) async throws { _ = try await send(settings) }

    private func send(_ settings: [String: Any]?) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(address.port)/mock")!)
        if let settings {
            request.httpMethod = "PUT"
            request.httpBody = try JSONSerialization.data(withJSONObject: settings)
        }
        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }
}
