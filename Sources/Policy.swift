/// Decides whether the lights should be on. Pure state, so it can be tested without hardware.
struct Policy {
    enum Mode: String, CaseIterable {
        case off, auto, on
    }

    private(set) var mode: Mode
    private(set) var cameraInUse = false
    /// A click while in Auto. It lasts until the camera next starts or stops.
    private(set) var override: Bool?

    init(mode: Mode) { self.mode = mode }

    var wantsOn: Bool {
        switch mode {
        case .on: true
        case .off: false
        case .auto: override ?? cameraInUse
        }
    }

    /// Whether to push our state to a light that has just appeared. In Auto with nothing
    /// happening we leave it alone, because another Mac may be the one using it.
    var claimsNewLights: Bool { mode != .auto || wantsOn }

    mutating func select(_ mode: Mode) {
        self.mode = mode
        override = nil
    }

    mutating func cameraChanged(inUse: Bool) {
        guard inUse != cameraInUse else { return }
        cameraInUse = inUse
        override = nil
    }

    mutating func toggle() {
        if mode == .auto { override = !wantsOn } else { mode = wantsOn ? .off : .on }
    }
}
