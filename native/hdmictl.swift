// hdmictl — disable / enable HDMI displays on macOS.
// Usage: hdmictl status | disable [--all-external] | enable | watch
import AppKit
import CoreGraphics
import Foundation
import IOKit

// MARK: - Private CoreGraphics API

@_silgen_name("CGSConfigureDisplayEnabled")
func CGSConfigureDisplayEnabled(_ config: CGDisplayConfigRef?, _ display: CGDirectDisplayID, _ enabled: Bool) -> CGError

// MARK: - Paths & state

let label = "com.hdmiguard.watcher"
let supportDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/HDMI Guard")
let stateURL = supportDir.appendingPathComponent("state.json")
let installedBinary = supportDir.appendingPathComponent("hdmictl")
let agentPlist = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/LaunchAgents/\(label).plist")

struct State: Codable {
    var disabled = false
    var allExternal = false
    var displayIDs: [UInt32] = []
    var names: [String: String] = [:]
}

func loadState() -> State {
    guard let data = try? Data(contentsOf: stateURL),
          let s = try? JSONDecoder().decode(State.self, from: data) else { return State() }
    return s
}

func saveState(_ s: State) {
    try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
    if let data = try? JSONEncoder().encode(s) { try? data.write(to: stateURL, options: .atomic) }
}

// MARK: - HDMI detection via IORegistry

struct HDMISink: Hashable { let vendor: UInt32; let product: UInt32; let serial: UInt32; let name: String; let via: String }

func pnpVendor(_ code: String) -> UInt32 {
    let chars = Array(code.uppercased().unicodeScalars)
    guard chars.count == 3 else { return 0 }
    return chars.reduce(0) { ($0 << 5) | (($1.value - 64) & 0x1F) }
}

/// All sinks currently connected whose downstream signal is HDMI.
func hdmiSinks() -> [HDMISink] {
    var result: [HDMISink] = []
    var iter: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPortTransportStateDisplayPort"), &iter) == KERN_SUCCESS else { return [] }
    defer { IOObjectRelease(iter) }
    while case let entry = IOIteratorNext(iter), entry != 0 {
        defer { IOObjectRelease(entry) }
        guard let props = IORegistryEntryCreateCFProperty(entry, "Metadata" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any] else { continue }
        let parentPort = (IORegistryEntryCreateCFProperty(entry, "ParentBuiltInPortTypeDescription" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String) ?? ""
        let dfp = (props["DFP Type Description"] as? String) ?? ""
        let branch = (props["BranchDeviceID"] as? String) ?? ""
        let isHDMI = dfp.uppercased() == "HDMI" || branch.uppercased().contains("HDMI") || parentPort.uppercased() == "HDMI"
        guard isHDMI, props["ProductID"] != nil else { continue }
        let via = parentPort.uppercased() == "HDMI" ? "HDMI port" : "\(parentPort.isEmpty ? "USB-C" : parentPort) → HDMI adapter"
        result.append(HDMISink(
            vendor: pnpVendor((props["ManufacturerName"] as? String) ?? ""),
            product: (props["ProductID"] as? NSNumber)?.uint32Value ?? 0,
            serial: (props["SerialNumber"] as? NSNumber)?.uint32Value ?? 0,
            name: (props["ProductName"] as? String) ?? "HDMI display",
            via: via))
    }
    return result
}

// MARK: - CoreGraphics displays

func onlineDisplays() -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    CGGetOnlineDisplayList(32, &ids, &count)
    return Array(ids.prefix(Int(count)))
}

func activeDisplays() -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    CGGetActiveDisplayList(32, &ids, &count)
    return Array(ids.prefix(Int(count)))
}

func displayName(_ id: CGDirectDisplayID) -> String {
    for screen in NSScreen.screens {
        if let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber, n.uint32Value == id {
            return screen.localizedName
        }
    }
    return "Display \(id)"
}

func matchSink(_ id: CGDirectDisplayID, _ sinks: [HDMISink]) -> HDMISink? {
    let v = CGDisplayVendorNumber(id), m = CGDisplayModelNumber(id), s = CGDisplaySerialNumber(id)
    return sinks.first { $0.vendor == v && $0.product == m && ($0.serial == 0 || s == 0 || $0.serial == s) }
}

/// Active displays that should be turned off.
func targets(allExternal: Bool) -> [CGDirectDisplayID] {
    let sinks = hdmiSinks()
    return activeDisplays().filter { id in
        CGDisplayIsBuiltin(id) == 0 && (allExternal || matchSink(id, sinks) != nil)
    }
}

@discardableResult
func setEnabled(_ ids: [CGDirectDisplayID], _ enabled: Bool) -> CGError {
    guard !ids.isEmpty else { return .success }
    var config: CGDisplayConfigRef?
    var err = CGBeginDisplayConfiguration(&config)
    guard err == .success else { return err }
    for id in ids {
        err = CGSConfigureDisplayEnabled(config, id, enabled)
        if err != .success { CGCancelDisplayConfiguration(config); return err }
    }
    return CGCompleteDisplayConfiguration(config, .forSession)
}

/// Turn off matching displays, never leaving the Mac with zero active displays.
func disableNow(_ state: inout State) -> (disabled: [String], error: String?) {
    let ids = targets(allExternal: state.allExternal)
    if ids.isEmpty { return ([], nil) }
    if activeDisplays().count - ids.count < 1 {
        return ([], "Refusing to disable: it would leave no active display (lid closed?)")
    }
    for id in ids { state.names[String(id)] = displayName(id) }
    let err = setEnabled(ids, false)
    if err != .success { return ([], "CoreGraphics error \(err.rawValue)") }
    state.displayIDs = Array(Set(state.displayIDs + ids)).sorted()
    return (ids.map { state.names[String($0)] ?? "Display \($0)" }, nil)
}

// MARK: - LaunchAgent

func sh(_ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: args[0])
    p.arguments = Array(args.dropFirst())
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run(); p.waitUntilExit()
}

func installAgent() {
    let fm = FileManager.default
    try? fm.createDirectory(at: supportDir, withIntermediateDirectories: true)
    let me = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    if me.path != installedBinary.path {
        try? fm.removeItem(at: installedBinary)
        try? fm.copyItem(at: me, to: installedBinary)
    }
    let plist: [String: Any] = [
        "Label": label,
        "ProgramArguments": [installedBinary.path, "watch"],
        "RunAtLoad": true,
        "KeepAlive": true,
        "ProcessType": "Background",
    ]
    try? fm.createDirectory(at: agentPlist.deletingLastPathComponent(), withIntermediateDirectories: true)
    (plist as NSDictionary).write(to: agentPlist, atomically: true)
    let uid = getuid()
    sh(["/bin/launchctl", "bootout", "gui/\(uid)/\(label)"])
    sh(["/bin/launchctl", "bootstrap", "gui/\(uid)", agentPlist.path])
}

func removeAgent() {
    sh(["/bin/launchctl", "bootout", "gui/\(getuid())/\(label)"])
    try? FileManager.default.removeItem(at: agentPlist)
}

func agentRunning() -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    p.arguments = ["print", "gui/\(getuid())/\(label)"]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run(); p.waitUntilExit()
    return p.terminationStatus == 0
}

// MARK: - Output

func printJSON(_ obj: Any) {
    if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
       let s = String(data: data, encoding: .utf8) { print(s) }
}

func fail(_ msg: String) -> Never {
    printJSON(["ok": false, "error": msg])
    exit(1)
}

// MARK: - Watcher

var pending = false
func enforce() {
    pending = false
    var state = loadState()
    guard state.disabled else { removeAgent(); exit(0) }
    _ = disableNow(&state)
    saveState(state)
}
func schedule() {
    guard !pending else { return }
    pending = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { enforce() }
}

// MARK: - Commands

let args = Array(CommandLine.arguments.dropFirst())
let command = args.first ?? "status"

switch command {
case "status":
    let state = loadState()
    let sinks = hdmiSinks()
    let active = Set(activeDisplays())
    var displays: [[String: Any]] = []
    for id in Set(onlineDisplays()).union(active) {
        let sink = matchSink(id, sinks)
        displays.append([
            "id": id,
            "name": displayName(id),
            "builtin": CGDisplayIsBuiltin(id) != 0,
            "hdmi": sink != nil,
            "connection": CGDisplayIsBuiltin(id) != 0 ? "Built-in" : (sink?.via ?? "External"),
            "active": active.contains(id),
        ])
    }
    let shown = Set(displays.compactMap { $0["id"] as? UInt32 })
    for id in state.displayIDs where !shown.contains(id) {
        displays.append([
            "id": id, "name": state.names[String(id)] ?? "Display \(id)", "builtin": false,
            "hdmi": true, "connection": "Disabled by HDMI Guard", "active": false,
        ])
    }
    printJSON([
        "ok": true,
        "disabled": state.disabled,
        "allExternal": state.allExternal,
        "watcherRunning": agentRunning(),
        "hdmiSinks": sinks.map { ["name": $0.name, "via": $0.via] },
        "displays": displays.sorted { ($0["id"] as! UInt32) < ($1["id"] as! UInt32) },
    ])

case "disable":
    var state = loadState()
    state.allExternal = args.contains("--all-external")
    let (names, error) = disableNow(&state)
    if let error { fail(error) }
    state.disabled = true
    saveState(state)
    installAgent()
    printJSON(["ok": true, "disabledDisplays": names])

case "enable":
    var state = loadState()
    state.disabled = false
    saveState(state)
    removeAgent()
    // Re-enable everything we turned off, plus any online-but-inactive external display.
    let active = Set(activeDisplays())
    let ids = Array(Set(state.displayIDs + onlineDisplays().filter { !active.contains($0) && CGDisplayIsBuiltin($0) == 0 }))
    var restored: [String] = []
    for id in ids where setEnabled([id], true) == .success {
        restored.append(state.names[String(id)] ?? displayName(id))
    }
    state.displayIDs = []
    state.names = [:]
    saveState(state)
    printJSON(["ok": true, "enabledDisplays": restored])

case "watch":
    // Background agent: keep HDMI displays off while the guard is active.
    CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
        if flags.contains(.addFlag) || flags.contains(.enabledFlag) || flags.contains(.setModeFlag) {
            DispatchQueue.main.async { schedule() }
        }
    }, nil)
    Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in schedule() }
    schedule()
    _ = NSApplication.shared
    RunLoop.main.run()

default:
    fail("Unknown command '\(command)'. Use: status | disable [--all-external] | enable | watch")
}
