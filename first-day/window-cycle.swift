import AppKit
import Carbon
import IOKit.hid

// macOS stores one global shortcut. Only claim an uncustomized binding.
let domain = "com.apple.symbolichotkeys" as CFString
let key = "AppleSymbolicHotKeys" as CFString
let marker = "ownsWindowCycle"
let binding: NSDictionary = ["enabled": true, "value": [
    "type": "standard", "parameters": [124, 10, 1048576]
]]
let manager = IOHIDManagerCreate(nil, 0)
IOHIDManagerSetDeviceMatching(manager, ["DeviceUsagePage": 1, "DeviceUsage": 6] as CFDictionary)

func eligible() -> Bool {
    guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
          !devices.isEmpty, devices.allSatisfy({
              (IOHIDDeviceGetProperty($0, "Built-In" as CFString) as? NSNumber)?.boolValue == true
          }), let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
    return unsafeBitCast(id, to: CFString.self) as String == "com.apple.keylayout.LatinAmerican"
}

func update(_ active: Bool) {
    CFPreferencesAppSynchronize(domain)
    guard var keys = CFPreferencesCopyAppValue(key, domain) as? [String: Any] else { return }
    let prefs = UserDefaults.standard
    if active {
        guard keys["27"] == nil else { return }
        prefs.set(true, forKey: marker)
        prefs.synchronize()
        keys["27"] = binding
    } else {
        guard prefs.bool(forKey: marker) else { return }
        guard keys["27"] as? NSDictionary == binding else {
            prefs.removeObject(forKey: marker)
            return
        }
        keys.removeValue(forKey: "27")
    }
    CFPreferencesSetAppValue(key, keys as CFDictionary, domain)
    guard CFPreferencesAppSynchronize(domain) else { exit(1) }
    if !active { prefs.removeObject(forKey: marker); prefs.synchronize() }
    let reload = Process()
    reload.executableURL = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings")
    reload.arguments = ["-u"]
    try? reload.run()
}

if CommandLine.arguments.contains("--restore") { update(false); exit(0) }
if CommandLine.arguments.contains("--check") { print(eligible()); exit(0) }
func refresh() { update(eligible()) }
IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, _ in DispatchQueue.main.async { refresh() } }, nil)
IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, _ in DispatchQueue.main.async { refresh() } }, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
let observer = DistributedNotificationCenter.default().addObserver(
    forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
    object: nil, queue: .main
) { _ in refresh() }
let wake = NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
) { _ in refresh() }
signal(SIGTERM, SIG_IGN)
let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
stop.setEventHandler { update(false); exit(0) }
stop.resume()
refresh()
RunLoop.main.run()
