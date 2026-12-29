import Foundation
import Network

/// One Elgato light, controlled through its local HTTP API.
@MainActor
final class Light: ObservableObject, Identifiable {
    /// Elgato's color temperature unit is the mired: 1,000,000 / kelvin.
    static let kelvinRange: ClosedRange<Double> = 2900...7000
    static let brightnessRange: ClosedRange<Double> = 3...100

    let id: String
    let name: String
    let model: String
    let isManual: Bool
    /// The Bonjour service, used to find the light again if its address changes.
    var endpoint: NWEndpoint?
    private(set) var address: Address

    @Published private(set) var isOn = false
    @Published private(set) var brightness = 20.0
    /// Nil for lights without a color temperature, such as the Light Strip in color mode.
    @Published private(set) var kelvin: Double?
    @Published private(set) var isReachable = true

    private var pending = Change()
    private var isSending = false

    struct Change: Encodable {
        var on: Int?
        var brightness: Int?
        var temperature: Int?
        var isEmpty: Bool { on == nil && brightness == nil && temperature == nil }

        /// Fills gaps from an older change; values already set are newer and win.
        mutating func merge(older: Change) {
            on = on ?? older.on
            brightness = brightness ?? older.brightness
            temperature = temperature ?? older.temperature
        }
    }

    private struct Status: Decodable {
        struct Item: Decodable {
            var on: Int
            var brightness: Double?
            var temperature: Double?
        }
        var lights: [Item]
    }

    private struct Info: Decodable {
        var productName: String?
        var displayName: String?
        var serialNumber: String?
    }

    private struct Update: Encodable {
        var numberOfLights = 1
        var lights: [Change]
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration)
    }()

    /// Fails if nothing at the address answers like an Elgato light.
    init?(connectingTo address: Address, endpoint: NWEndpoint? = nil, isManual: Bool = false) async {
        guard let info: Info = try? await Self.get("accessory-info", from: address),
              let status: Status = try? await Self.get("lights", from: address), !status.lights.isEmpty else { return nil }
        self.address = address
        self.endpoint = endpoint
        self.isManual = isManual
        id = info.serialNumber.flatMap { $0.isEmpty ? nil : $0 } ?? address.text
        model = info.productName ?? "Elgato light"
        // The light's own name can be blank even when it announces one over Bonjour.
        var announcedName: String?
        if case .service(let service, _, _, _) = endpoint { announcedName = service }
        name = info.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? announcedName ?? model
        show(status)
    }

    // MARK: Control

    func set(on: Bool) {
        isOn = on
        send(Change(on: on ? 1 : 0))
    }

    func set(brightness: Double) {
        self.brightness = brightness
        send(Change(brightness: Int(brightness.rounded())))
    }

    func set(kelvin: Double) {
        self.kelvin = kelvin
        send(Change(temperature: Int((1_000_000 / kelvin).rounded())))
    }

    /// Blinks the light so you can tell which one it is.
    func identify() {
        Task { _ = try? await Self.session.data(for: Self.request("identify", at: address, method: "POST")) }
    }

    /// Turns the light off before returning. Used as the Mac goes to sleep.
    func turnOffNow() {
        isOn = false
        guard let body = try? JSONEncoder().encode(Update(lights: [Change(on: 0)])) else { return }
        let done = DispatchSemaphore(value: 0)
        Self.session.dataTask(with: Self.request("lights", at: address, method: "PUT", body: body)) { _, _, _ in done.signal() }.resume()
        _ = done.wait(timeout: .now() + 2)
    }

    /// Reads the light's state, since its button or another app may have changed it.
    func refresh() async {
        if !isReachable, let endpoint, let found = await Discovery.resolve(endpoint) { address = found }
        guard !isSending else { return }
        do {
            let status: Status = try await Self.get("lights", from: address)
            isReachable = true
            if !pending.isEmpty {
                send(Change()) // deliver what failed earlier
            } else if !isSending {
                show(status)
            }
        } catch {
            isReachable = false
        }
    }

    /// Sends one request at a time. Changes made meanwhile, such as while dragging a
    /// slider, are combined into the next one.
    private func send(_ change: Change) {
        var merged = change
        merged.merge(older: pending)
        pending = merged
        guard !isSending else { return }
        isSending = true
        Task {
            defer { isSending = false }
            while !pending.isEmpty {
                let next = pending
                pending = Change()
                do {
                    let body = try JSONEncoder().encode(Update(lights: [next]))
                    _ = try await Self.load(Self.request("lights", at: address, method: "PUT", body: body))
                    isReachable = true
                } catch {
                    pending.merge(older: next) // kept for the next refresh
                    isReachable = false
                    return
                }
            }
        }
    }

    private func show(_ status: Status) {
        guard let item = status.lights.first else { return }
        isOn = item.on != 0
        if let value = item.brightness { brightness = min(max(value, Self.brightnessRange.lowerBound), 100) }
        kelvin = item.temperature.flatMap { $0 > 0 ? min(max(1_000_000 / $0, 2900), 7000) : nil }
    }

    // MARK: HTTP

    private static func request(_ path: String, at address: Address, method: String = "GET", body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: URL(string: "http://\(address.host):\(address.port)/elgato/\(path)")!)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return request
    }

    private static func load(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private static func get<T: Decodable>(_ path: String, from address: Address) async throws -> T {
        try JSONDecoder().decode(T.self, from: await load(request(path, at: address)))
    }
}
