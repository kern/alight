import AppKit
import Combine
import Network
import ServiceManagement

@MainActor
final class AlightModel: ObservableObject {
    @Published private(set) var policy: Policy
    @Published private(set) var lights: [Light] = []
    @Published private(set) var networkBlocked = false
    @Published private(set) var message: String?
    @Published private(set) var opensAtLogin = false
    // Kept here rather than in @State, which needs a full Xcode install to compile.
    @Published var isAddingLight = false {
        didSet { message = nil }
    }
    @Published var newAddress = ""
    @Published var turnsOffWithMac: Bool {
        didSet { defaults.set(turnsOffWithMac, forKey: "turnsOffWithMac") }
    }
    var isPanelOpen = false {
        didSet { if isPanelOpen { refresh() } }
    }

    private let defaults = UserDefaults.standard
    private var discovery: Discovery?
    private var camera: CameraMonitor?
    private var connecting = Set<String>()
    private var lightChanges: [String: AnyCancellable] = [:]
    private var cameraOffTask: Task<Void, Never>?
    private var ticks = 0

    init() {
        defaults.register(defaults: ["turnsOffWithMac": true])
        turnsOffWithMac = defaults.bool(forKey: "turnsOffWithMac")
        policy = Policy(mode: defaults.string(forKey: "mode").flatMap(Policy.Mode.init) ?? .auto)

        camera = CameraMonitor { [weak self] inUse in
            MainActor.assumeIsolated { self?.cameraChanged(inUse) }
        }
        discovery = Discovery(
            onFound: { [weak self] endpoints in MainActor.assumeIsolated { self?.found(endpoints) } },
            onBlocked: { [weak self] blocked in MainActor.assumeIsolated { self?.networkBlocked = blocked } })
        connectManualLights()
        observeSleep()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
    }

    /// What the menu bar shows: the lights' real state, or our intent before any are found.
    var isLit: Bool { lights.isEmpty ? false : lights.contains { $0.isOn } }

    // MARK: Mode

    func select(_ mode: Policy.Mode) {
        policy.select(mode)
        defaults.set(mode.rawValue, forKey: "mode")
        apply()
    }

    /// A click on the menu bar icon.
    func toggle() {
        // The light's own button may have changed it, so always do the visible opposite.
        if !lights.isEmpty, policy.wantsOn != isLit {
            lights.forEach { $0.set(on: policy.wantsOn) }
            return
        }
        policy.toggle()
        defaults.set(policy.mode.rawValue, forKey: "mode")
        apply()
    }

    private func apply() {
        lights.forEach { $0.set(on: policy.wantsOn) }
    }

    private func cameraChanged(_ inUse: Bool) {
        cameraOffTask?.cancel()
        guard inUse != policy.cameraInUse else { return }
        // Apps often stop and restart the camera when switching, so wait before turning off.
        cameraOffTask = Task {
            if !inUse {
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { return }
            }
            policy.cameraChanged(inUse: inUse)
            if policy.mode == .auto { lights.forEach { $0.set(on: policy.wantsOn) } }
        }
    }

    // MARK: Finding lights

    private func found(_ endpoints: [NWEndpoint]) {
        for endpoint in endpoints {
            guard case .service(let name, _, _, _) = endpoint, !connecting.contains(name),
                  !lights.contains(where: { $0.endpoint == endpoint }) else { continue }
            connecting.insert(name)
            Task {
                defer { connecting.remove(name) }
                for attempt in 0..<5 {
                    if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
                    if let address = await Discovery.resolve(endpoint),
                       let light = await Light(connectingTo: address, endpoint: endpoint) {
                        return add(light)
                    }
                }
            }
        }
    }

    private func add(_ light: Light) {
        if let known = lights.first(where: { $0.id == light.id }) {
            if known.endpoint == nil || !known.isReachable { known.endpoint = light.endpoint ?? known.endpoint }
            return
        }
        lights.append(light)
        lights.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        lightChanges[light.id] = light.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.objectWillChange.send() }
        if policy.claimsNewLights { light.set(on: policy.wantsOn) }
    }

    /// Searches again from scratch.
    func searchAgain() {
        message = nil
        discovery?.start()
        connectManualLights()
        refresh()
    }

    // MARK: Lights added by address

    private var manualAddresses: [String] {
        get { defaults.stringArray(forKey: "manualAddresses") ?? [] }
        set { defaults.set(newValue, forKey: "manualAddresses") }
    }

    private func connectManualLights() {
        for text in manualAddresses where !connecting.contains(text) && !lights.contains(where: { $0.address.text == text }) {
            guard let address = Address(text) else { continue }
            connecting.insert(text)
            Task {
                defer { connecting.remove(text) }
                if let light = await Light(connectingTo: address, isManual: true) { add(light) }
            }
        }
    }

    /// Connects to the address typed in the panel, and remembers it if a light answers.
    func addLight() async {
        guard let address = Address(newAddress) else {
            message = "“\(newAddress)” isn't a valid address. Try something like 192.168.0.50."
            return
        }
        guard let light = await Light(connectingTo: address, isManual: true) else {
            message = "No Elgato light answered at \(address.text)."
            return
        }
        if !manualAddresses.contains(address.text) { manualAddresses.append(address.text) }
        add(light)
        newAddress = ""
        isAddingLight = false
    }

    func remove(_ light: Light) {
        manualAddresses.removeAll { $0 == light.address.text }
        lights.removeAll { $0.id == light.id }
        lightChanges[light.id] = nil
    }

    // MARK: Staying in sync

    private func tick() {
        ticks += 1
        // Every 3 seconds while you're looking, every 15 otherwise.
        if isPanelOpen || ticks % 5 == 0 {
            lights.forEach { light in Task { await light.refresh() } }
            connectManualLights()
        }
    }

    private func observeSleep() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // Only if this Mac wanted the lights on; another Mac may be using them.
                guard let self, self.turnsOffWithMac, self.policy.wantsOn else { return }
                self.lights.filter(\.isReachable).forEach { $0.turnOffNow() }
            }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.discovery?.start()
                if let inUse = self.camera?.isInUse { self.cameraChanged(inUse) }
                if self.turnsOffWithMac, self.policy.wantsOn { self.apply() }
            }
        }
    }

    // MARK: Settings

    private func refresh() {
        opensAtLogin = SMAppService.mainApp.status == .enabled
        lights.forEach { light in Task { await light.refresh() } }
    }

    func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "Couldn't change the login item: \(error.localizedDescription)"
        }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openNetworkSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocalNetwork")!)
    }

    /// alight://on, alight://off, alight://auto and alight://toggle
    func handle(_ url: URL) {
        guard let command = url.host?.lowercased() else { return }
        if command == "toggle" { toggle() } else if let mode = Policy.Mode(rawValue: command) { select(mode) }
    }
}
