import AppKit
import ApplicationServices
import PNShell
import PNSystem
import PNDevices

// pn-diagnose: the S05/S06 trial runs. Prints what works on this Mac, so the build plan can be
// adjusted before anything is built on top of a risky API. Usage: pn-diagnose [--json]

@MainActor
func run() async {
    _ = NSApplication.shared // NSScreen needs an app instance
    var report: [(String, String, String)] = [] // (area, result, detail)
    func add(_ area: String, _ ok: Bool?, _ detail: String) {
        report.append((area, ok == nil ? "LIMITED" : (ok! ? "WORKS" : "NO"), detail))
    }

    // S05 · Geometry
    for screen in NSScreen.screens {
        let g = NotchGeometry(screen: screen)
        let builtIn = NSScreen.builtIn == screen ? "built-in" : "external"
        add("Geometry · \(screen.localizedName)", true,
            "\(builtIn), \(Int(screen.frame.width))×\(Int(screen.frame.height)) pt @\(screen.backingScaleFactor)x, " +
            "safeTop=\(screen.safeAreaInsets.top), kind=\(g.kind.rawValue), notch=\(Int(g.notchRect.width))×\(Int(g.notchRect.height)) " +
            "at x=\(Int(g.notchRect.minX - g.screenFrame.minX)), menuBar=\(Int(g.menuBarHeight))")
    }

    // S06 · Brightness
    if DisplayBrightness.isAvailable, let b = DisplayBrightness.get() {
        add("Brightness (DisplayServices)", true, String(format: "built-in reads %.2f; set is available", b))
    } else {
        add("Brightness (DisplayServices)", false, DisplayBrightness.isAvailable ? "symbols load but read failed (external main display?)" : "symbols missing")
    }

    // S06 · Media keys
    let trusted = MediaKeyTapProbe.isTrusted
    let tap = MediaKeyTapProbe.canCreateTap()
    add("Media-key tap (CGEventTap)", tap ? true : (trusted ? false : nil),
        tap ? "tap created; HUD suppression is possible" : "Accessibility not granted to this process (expected from a terminal); the app will ask")

    // S06 · Battery
    if let b = BatterySnapshot.current() {
        add("Battery (IOKit.ps)", true, "\(b.percent)% charging=\(b.isCharging) plugged=\(b.isPluggedIn) charged=\(b.isCharged)")
    } else {
        add("Battery (IOKit.ps)", nil, "no internal battery")
    }

    // S06 · Now Playing
    let loads = MediaRemoteProbe.frameworkLoads
    let keys = MediaRemoteProbe.nowPlayingKeyCount()
    add("Now Playing · direct MediaRemote", keys.map { $0 > 0 } ?? false,
        "framework loads=\(loads), keys returned=\(keys.map(String.init) ?? "symbol missing"). 0 means blocked (macOS 15.4+) or nothing playing; PulseNotch uses mediaremote-adapter")

    // S06 · Bluetooth
    let found = await BluetoothProbe.pairedDevices()
    let devices = found ?? []
    let connected = devices.filter(\.isConnected).map(\.name)
    let battery = BluetoothProbe.systemProfilerBatteryLines()
    add("Bluetooth (IOBluetooth)", found == nil ? false : (devices.isEmpty ? nil : true),
        found == nil ? "timed out (permission prompt not answered, or Bluetooth off)" : "\(devices.count) paired, connected: \(connected.isEmpty ? "none" : connected.joined(separator: ", ")); battery lines from system_profiler: \(battery.isEmpty ? "none" : battery.joined(separator: " | "))")

    // Output
    if CommandLine.arguments.contains("--json") {
        let rows = report.map { ["area": $0.0, "result": $0.1, "detail": $0.2] }
        let data = try! JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    } else {
        print("PulseNotch diagnostics · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n")
        for (area, result, detail) in report {
            print("[\(result)] \(area)\n        \(detail)")
        }
    }
}

/// `pn-diagnose focus`: the PRD §7 focus-safety check. Hovers and clicks the running island with
/// synthetic events and confirms the frontmost app never changes. Moves the pointer for ~2 s and
/// puts it back. Needs Accessibility for the terminal (to post events).
@MainActor
func focusCheck() async {
    guard let screen = NSScreen.builtIn ?? NSScreen.main else { print("no screen"); return }
    let g = NotchGeometry(screen: screen)
    let before = NSWorkspace.shared.frontmostApplication
    let original = CGEvent(source: nil)?.location ?? .zero
    let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
    func cg(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: primaryHeight - p.y) } // AppKit → CG coordinates
    let notchCenter = cg(CGPoint(x: g.notchRect.midX, y: g.notchRect.midY))
    let inIsland = cg(CGPoint(x: g.notchRect.midX + 150, y: g.screenFrame.maxY - 120))
    // Warping needs no permission; posted events are dropped unless this process has Accessibility.
    func move(_ p: CGPoint) { CGWarpMouseCursorPosition(p) }
    let canClick = AXIsProcessTrusted()
    func click(_ p: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    }
    var results: [(String, Bool)] = []
    move(notchCenter); try? await Task.sleep(for: .milliseconds(700))
    results.append(("hover over the notch keeps focus", NSWorkspace.shared.frontmostApplication == before))
    move(inIsland); try? await Task.sleep(for: .milliseconds(300))
    if canClick {
        click(inIsland); try? await Task.sleep(for: .milliseconds(400))
        results.append(("click inside the expanded island keeps focus", NSWorkspace.shared.frontmostApplication == before))
    } else {
        print("(click step skipped: give this terminal Accessibility to post clicks)")
    }
    move(original); try? await Task.sleep(for: .milliseconds(800))
    results.append(("island closes again; focus still unchanged", NSWorkspace.shared.frontmostApplication == before))
    print("Frontmost app: \(before?.localizedName ?? "?")")
    for (name, ok) in results { print("[\(ok ? "PASS" : "FAIL")] \(name)") }
}

Task { @MainActor in
    if CommandLine.arguments.contains("focus") { await focusCheck() } else { await run() }
    exit(0)
}
RunLoop.main.run()
