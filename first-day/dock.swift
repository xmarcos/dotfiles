import Foundation

// Only unpin listed apps. Preserve other tiles, their order and bookmark data.
let action = CommandLine.arguments.dropFirst().first ?? "check"
guard ["check", "apply"].contains(action) else { exit(2) }
let list = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("dock-unpin.txt")
let ids = Set(try String(contentsOf: list, encoding: .utf8)
    .components(separatedBy: .newlines)
    .map { $0.components(separatedBy: "#")[0].trimmingCharacters(in: .whitespaces) }
    .filter { !$0.isEmpty })
let domain = "com.apple.dock" as CFString
let key = "persistent-apps" as CFString
typealias Tile = [String: Any]
guard let tiles = CFPreferencesCopyAppValue(key, domain) as? [Tile] else {
    print("Dock has no saved app list.")
    exit(0)
}
let kept = tiles.filter { tile in
    guard let data = tile["tile-data"] as? Tile,
          let id = data["bundle-identifier"] as? String, ids.contains(id) else { return true }
    print("Unpin \(data["file-label"] as? String ?? id)")
    return false
}
if kept.count == tiles.count {
    print("Dock pins match.")
    exit(0)
}
if action == "check" { exit(1) }
let home = FileManager.default.homeDirectoryForCurrentUser
let state = ProcessInfo.processInfo.environment["XDG_STATE_HOME"] ?? home.appendingPathComponent(".local/state").path
let dir = URL(fileURLWithPath: state).appendingPathComponent("dotfiles")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let backup = dir.appendingPathComponent("dock-pins-\(UUID().uuidString).plist")
try PropertyListSerialization.data(fromPropertyList: tiles, format: .binary, options: 0)
    .write(to: backup, options: .atomic)
print("Saved previous Dock pins to \(backup.path)")
CFPreferencesSetAppValue(key, kept as CFArray, domain)
guard CFPreferencesAppSynchronize(domain) else { exit(1) }
