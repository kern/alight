// Run with: make test
var failures = 0
func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok    \(name)" : "FAIL  \(name)")
    if !condition { failures += 1 }
}

var auto = Policy(mode: .auto)
check(!auto.wantsOn, "auto: off while the camera is idle")
check(!auto.claimsNewLights, "auto: leaves new lights alone while idle")
auto.cameraChanged(inUse: true)
check(auto.wantsOn && auto.claimsNewLights, "auto: on while the camera is in use")
auto.toggle()
check(!auto.wantsOn && auto.mode == .auto, "auto: a click turns off but stays in auto")
auto.cameraChanged(inUse: true)
check(!auto.wantsOn, "auto: a repeated camera event keeps the override")
auto.cameraChanged(inUse: false)
auto.cameraChanged(inUse: true)
check(auto.wantsOn, "auto: the next camera use clears the override")
auto.select(.off)
check(!auto.wantsOn, "off: ignores the camera")
auto.toggle()
check(auto.mode == .on && auto.wantsOn, "off: a click switches to on")
auto.cameraChanged(inUse: false)
check(auto.wantsOn, "on: ignores the camera")
auto.toggle()
check(auto.mode == .off, "on: a click switches to off")

check(Address("192.168.0.199") == Address(host: "192.168.0.199"), "address: default port")
check(Address(" light.local:80 ") == Address(host: "light.local", port: 80), "address: host and port")
check(["", ":80", "a:b", "a:0", "a/b", "1:2:3"].allSatisfy { Address($0) == nil }, "address: rejects bad input")

if failures > 0 { fatalError("\(failures) failed") }
