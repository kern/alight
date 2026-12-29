import Foundation
import Network

/// Runs the real networking code against the pretend light.
@MainActor func testLight() async throws {
    let mock = try MockLight()
    defer { mock.stop() }

    // MARK: Connecting

    guard let light = await Light(connectingTo: mock.address) else { return check(false, "connect: finds the light") }
    check(light.name == mock.name && light.model == "Elgato Key Light", "connect: reads the name and model")
    check(!light.isOn && light.brightness == 20 && light.kelvin.map { Int($0) } == 4694, "connect: reads the current state")

    // MARK: Control

    light.set(on: true)
    check(light.isOn, "control: shows a change right away")
    check(await eventually { try await mock.state().light["on"] == 1 }, "control: turns on")
    light.set(brightness: 55.4)
    check(await eventually { try await mock.state().light["brightness"] == 55 }, "control: sets brightness")
    light.set(kelvin: 5000)
    check(await eventually { try await mock.state().light["temperature"] == 200 }, "control: converts kelvin to the light's units")
    light.identify()
    check(await eventually { try await mock.state().identified == 1 }, "control: blinks to identify")

    try await mock.set(["changes": [], "delay": 0.2])
    for value in 30...80 { light.set(brightness: Double(value)) }
    light.set(on: false)
    check(await eventually { let state = try await mock.state(); return state.light["brightness"] == 80 && state.light["on"] == 0 },
          "slider: the last value wins")
    check(try await mock.state().changes.count <= 3, "slider: a burst becomes a few requests")
    try await mock.set(["delay": 0])

    light.set(on: true)
    check(await eventually { try await mock.state().light["on"] == 1 }, "sleep: starts on")
    light.turnOffNow()
    check(try await mock.state().light["on"] == 0, "sleep: off before returning")

    // MARK: Staying in sync

    try await mock.set(["lights": [["on": 1, "brightness": 42, "temperature": 250]]])
    await light.refresh()
    check(light.isOn && light.brightness == 42 && light.kelvin == 4000, "refresh: picks up changes made elsewhere")
    try await mock.set(["lights": [["on": 1, "brightness": 0, "temperature": 1000]]])
    await light.refresh()
    check(light.brightness == 3 && light.kelvin == 2900, "refresh: keeps values within the sliders")
    try await mock.set(["lights": [["on": 1, "brightness": 50]]])
    await light.refresh()
    check(light.kelvin == nil, "refresh: accepts a light with no temperature")

    // MARK: Faults

    for fault in ["drop", "error", "garbage"] {
        try await mock.set(["fault": fault])
        await light.refresh()
        check(!light.isReachable, "\(fault): marked as not responding")
        check(light.brightness == 50, "\(fault): keeps the last known state")
        check(await Light(connectingTo: mock.address) == nil, "\(fault): not mistaken for a light")
        try await mock.set(["fault": NSNull()])
        await light.refresh()
        check(light.isReachable, "\(fault): recovers")
    }

    try await mock.set(["fault": "drop"])
    light.set(on: false)
    check(await eventually { !light.isReachable }, "dropout: a failed change is noticed")
    light.set(brightness: 65)
    light.set(brightness: 70)
    try await Task.sleep(for: .milliseconds(300))
    try await mock.set(["fault": NSNull()])
    await light.refresh()
    check(await eventually { let state = try await mock.state(); return state.light["on"] == 0 && state.light["brightness"] == 70 },
          "dropout: missed changes arrive when the light returns")

    // MARK: Names and odd replies

    let endpoint = NWEndpoint.service(name: "Office Light", type: "_elg._tcp", domain: "local.", interface: nil)
    try await mock.set(["info": ["productName": "Key Light Air", "displayName": "", "serialNumber": ""]])
    check(await Light(connectingTo: mock.address, endpoint: endpoint)?.name == "Office Light", "name: blank uses the Bonjour name")
    let nameless = await Light(connectingTo: mock.address)
    check(nameless?.name == "Key Light Air", "name: blank with no Bonjour name uses the model")
    check(nameless?.id == mock.address.text, "name: blank serial number uses the address")
    try await mock.set(["info": [String: String]()])
    check(await Light(connectingTo: mock.address)?.name == "Elgato light", "name: empty info still works")
    try await mock.set(["lights": [[String: Int]]()])
    check(await Light(connectingTo: mock.address) == nil, "connect: rejects a device with no lights")

    // MARK: Discovery

    var found: NWEndpoint?
    let discovery = Discovery(service: MockLight.service, onFound: { endpoints in
        MainActor.assumeIsolated {
            found = endpoints.first { if case .service(mock.name, _, _, _) = $0 { true } else { false } }
        }
    }, onBlocked: { _ in })
    check(await eventually { found != nil }, "discovery: finds the light")
    if let found { check(await Discovery.resolve(found)?.port == mock.address.port, "discovery: works out its address") }
    withExtendedLifetime(discovery) {}
}
