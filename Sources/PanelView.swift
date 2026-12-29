import SwiftUI

struct PanelView: View {
    @ObservedObject var model: AlightModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Mode", selection: Binding(get: { model.policy.mode }, set: model.select)) {
                    Text("Off").tag(Policy.Mode.off)
                    Text("Auto").tag(Policy.Mode.auto)
                    Text("On").tag(Policy.Mode.on)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(modeDescription).font(.caption).foregroundStyle(.secondary)
            }

            Divider()

            if model.lights.isEmpty { emptyState } else {
                ForEach(model.lights) { LightRow(light: $0, model: model) }
            }

            if let message = model.message {
                Text(message).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }

            if model.isAddingLight { addressField }

            HStack {
                Button("Search Again", action: model.searchAgain)
                Button(model.isAddingLight ? "Cancel" : "Add by Address…") { model.isAddingLight.toggle() }
            }
            .controlSize(.small)

            Divider()

            toggle("Turn off when the Mac sleeps", isOn: $model.turnsOffWithMac)
            toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))

            Divider()

            HStack {
                Text("Click the light to switch. Right-click for this panel.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private var modeDescription: String {
        switch model.policy.mode {
        case .off: "Lights stay off"
        case .on: "Lights stay on"
        case .auto:
            if model.policy.override != nil { "Switched by hand until the camera next starts or stops" }
            else if model.policy.cameraInUse { "Camera in use, lights on" }
            else { "Lights turn on when the camera is in use" }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.networkBlocked {
                Text("Alight can't search your network").font(.headline)
                Text("Allow Alight under Local Network in Privacy & Security settings.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Button("Open Settings", action: model.openNetworkSettings)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking for lights…").font(.headline)
                }
                Text("Make sure the light is plugged in and on the same network as this Mac.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var addressField: some View {
        HStack {
            TextField("IP address, such as 192.168.0.50", text: $model.newAddress).onSubmit(add)
            Button("Add", action: add).disabled(model.newAddress.isEmpty)
        }
    }

    private func add() {
        Task { await model.addLight() }
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch)
    }
}

private struct LightRow: View {
    @ObservedObject var light: Light
    let model: AlightModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { light.isOn }, set: light.set(on:))) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(light.name).font(.headline)
                    Text(light.isReachable ? light.model : "Not responding")
                        .font(.caption).foregroundStyle(light.isReachable ? Color.secondary : .red)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .contextMenu {
                Button("Blink to Identify", action: light.identify)
                if light.isManual { Button("Remove") { model.remove(light) } }
            }

            slider("Brightness", value: Binding(get: { light.brightness }, set: light.set(brightness:)),
                   in: Light.brightnessRange, icons: ("sun.min", "sun.max"), text: "\(Int(light.brightness.rounded()))%")
            if let kelvin = light.kelvin {
                slider("Color temperature", value: Binding(get: { kelvin }, set: light.set(kelvin:)),
                       in: Light.kelvinRange, icons: ("flame", "snowflake"), text: "\(Int((kelvin / 50).rounded()) * 50)K")
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>,
                        icons: (String, String), text: String) -> some View {
        HStack(spacing: 8) {
            Slider(value: value, in: range) { Text(title) } minimumValueLabel: {
                Image(systemName: icons.0)
            } maximumValueLabel: {
                Image(systemName: icons.1)
            }
            .labelsHidden()
            Text(text).font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
        }
        .help(title)
    }
}
