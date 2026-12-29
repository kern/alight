import CoreMediaIO
import Foundation

/// Reports when any app starts or stops using any camera. It reads the "running
/// somewhere" flag macOS keeps for each camera, so it never opens the camera itself
/// and needs no camera permission.
final class CameraMonitor {
    private let onChange: (Bool) -> Void
    private var watched: [CMIOObjectID: CMIOObjectPropertyListenerBlock] = [:]
    private var deviceListListener: CMIOObjectPropertyListenerBlock?

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        let listener: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.watchDevices() }
        deviceListListener = listener
        var address = Self.address(kCMIOHardwarePropertyDevices)
        CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &address, .main, listener)
        watchDevices()
    }

    var isInUse: Bool { watched.keys.contains(where: Self.isRunning) }

    private func watchDevices() {
        let devices = Set(Self.devices())
        var address = Self.address(kCMIODevicePropertyDeviceIsRunningSomewhere)
        for (device, listener) in watched where !devices.contains(device) {
            CMIOObjectRemovePropertyListenerBlock(device, &address, .main, listener)
            watched[device] = nil
        }
        for device in devices where watched[device] == nil {
            let listener: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.report() }
            CMIOObjectAddPropertyListenerBlock(device, &address, .main, listener)
            watched[device] = listener
        }
        report()
    }

    private func report() { onChange(isInUse) }

    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector),
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private static func devices() -> [CMIOObjectID] {
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var address = address(kCMIOHardwarePropertyDevices)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    private static func isRunning(_ device: CMIOObjectID) -> Bool {
        var address = address(kCMIODevicePropertyDeviceIsRunningSomewhere)
        var running: UInt32 = 0
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return CMIOObjectGetPropertyData(device, &address, 0, nil, size, &used, &running) == noErr && running != 0
    }
}
