#if DEBUG
import AppKit
import PNCore
import PNMedia
import PNDevices

/// Debug-only music & device demos for Figma parity checks (original covers from the Figma
/// *Album Covers* board; invented songs). Nothing here talks to a real player.
extension AppDelegate {
    func handleMediaDemo(_ name: String, _ arg: String?) -> Bool {
        let now = Date()
        func cover(_ n: Int) -> Data? { NSImage(named: "demo-cover-\(n)")?.tiffRepresentation }
        func coverURL(_ n: Int) -> URL? {
            guard let d = cover(n), let png = NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:]) else { return nil }
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("pn-demo-cover-\(n).png")
            try? png.write(to: u); return u
        }
        switch name {
        case "song", "lyrics", "upnext":
            let elapsed: TimeInterval = name == "upnext" ? 214 - 9 : (name == "lyrics" ? 79 : 84)
            media.demoQueue = .queue(context: "Late Night Mix", items: [
                QueueItem(id: "q1", track: Track(title: "Glass Hours", artist: "Mira Vale", duration: 198), artworkURL: coverURL(2)),
                QueueItem(id: "q2", track: Track(title: "Paper Lanterns", artist: "The Quiet Kind", duration: 241), artworkURL: coverURL(3)),
                QueueItem(id: "q3", track: Track(title: "Low Tide", artist: "Harbor Lights", duration: 187), artworkURL: coverURL(4)),
            ], canPlayNow: true, canReorder: true)
            media.hub.apply(PlaybackState(bundleID: MediaHub.demoBundleID, source: .spotify,
                                          track: Track(title: "Afterglow", artist: "Neon Coast", album: "Night Drive", duration: 214, id: "pulsenotch.demo.1"),
                                          isPlaying: arg != "paused", elapsed: elapsed, timestamp: now, shuffle: false, repeatMode: .off,
                                          liked: true, artwork: cover(1), startedAt: now, capabilities: .all))
            media.refreshQueue()
            if name == "lyrics" { settings[Settings.lyricsEnabled] = true; media.ui.tab = .lyrics }
            if name == "upnext" { media.ui.tab = .upNext }
            if name == "song" { media.ui.tab = .player }
        case "consent":
            settings[Settings.lyricsEnabled] = false; media.ui.tab = .lyrics
            island.setExpanded(true); shared.select("media")
        case "lyricline":
            settings[Settings.lyricsEnabled] = true
            settings[Settings.lyricsInCompact] = arg != "off"
        case "sources": media.showingSources = true; island.setExpanded(true); shared.select("media")
        case "stop":
            media.demoQueue = nil
            media.hub.remove(bundleID: MediaHub.demoBundleID)
        case "identify":
            media.recognizer.toggle()
        case "airpods", "airpods-low", "headphones", "keyboard", "disconnect":
            let addr = "00:00:00:00:00:01"
            var meta: [String: String]
            switch name {
            case "headphones": meta = ["kind": "headphones", "art": "genericHeadphones", "main": "62"]
            case "keyboard": meta = ["kind": "keyboard", "art": "keyboard", "main": "48"]
            default: meta = ["kind": "airpods.pro", "art": "earbudsWithCase", "left": "100", "right": "100", "case": "80",
                             "route": "Playing through AirPods"]
            }
            meta["address"] = addr; meta["count"] = "1"
            let title = name == "headphones" ? "Studio Headphones" : (name == "keyboard" ? "Magic Keyboard" : "AirPods Pro")
            if name == "airpods-low" {
                meta["left"] = "9"; meta["right"] = "76"; meta["low"] = "left"; meta["level"] = "9"
                store.upsert(Activity(id: "devices.lowBattery.\(addr)", kind: .batteryCritical, category: .devices, lifetime: .transientThenDot(seconds: 5),
                                      style: .banner, content: .init(title: title, subtitle: "About 20 min of listening left", meta: meta),
                                      renderer: "device.lowBattery", startedAt: now))
            } else if name == "disconnect" {
                store.upsert(Activity(id: "devices.disconnect.\(addr)", kind: .connection, category: .devices, lifetime: .transient(seconds: 2),
                                      style: .banner, content: .init(title: title, subtitle: "Disconnected", meta: meta),
                                      renderer: "device.disconnect", startedAt: now))
            } else {
                store.upsert(Activity(id: "devices.connect.\(addr)", kind: .connection, category: .devices, lifetime: .transient(seconds: 4),
                                      style: .banner, content: .init(title: title, subtitle: "Connected", meta: meta),
                                      renderer: "device.connect", startedAt: now))
            }
        case "buds", "buds-low", "buds-nobattery", "buds-stem", "buds-pebble", "speaker", "headset", "mouse", "trackpad", "controller", "gadget":
            let table: [String: (String, DeviceKind, [String: String])] = [
                "buds": ("oraimo SpaceBuds 2", .earbuds, ["left": "84", "right": "79", "case": "60"]),
                "buds-low": ("oraimo SpaceBuds 2", .earbuds, ["left": "8", "right": "71", "low": "left", "level": "8"]),
                "buds-nobattery": ("oraimo SpaceBuds 2", .earbuds, [:]),
                "buds-stem": ("oraimo FreePods 3", .earbuds, ["left": "62", "right": "58", "case": "40"]),
                "buds-pebble": ("Galaxy Buds2 Pro", .earbuds, ["left": "91", "right": "88"]),
                "speaker": ("Boom Speaker", .speaker, ["main": "58"]),
                "headset": ("WH-1000XM5", .headphones, ["main": "66"]),
                "mouse": ("MX Master 3S", .mouse, ["main": "35"]),
                "trackpad": ("Touch Pad", .trackpad, ["main": "90"]),
                "controller": ("Wireless Controller", .gameController, ["main": "44"]),
                "gadget": ("Tracker Tag", .other, [:]),
            ]
            let (title, kind, battery) = table[name]!
            let addr = "00:00:00:00:00:0\(name.count % 9)"
            var meta = battery.merging(["kind": kind.metaValue, "art": kind.art(name: title).rawValue, "address": addr, "count": "1"]) { a, _ in a }
            if kind.isAudio { meta["route"] = "Playing through \(title)" }
            if name == "buds-low" {
                store.upsert(Activity(id: "devices.lowBattery.\(addr)", kind: .batteryCritical, category: .devices, lifetime: .transientThenDot(seconds: 5),
                                      style: .banner, content: .init(title: title, subtitle: "Charge the left earbud soon", meta: meta),
                                      renderer: "device.lowBattery", startedAt: now))
            } else {
                store.upsert(Activity(id: "devices.connect.\(addr)", kind: .connection, category: .devices, lifetime: .transient(seconds: 4),
                                      style: .banner, content: .init(title: title, subtitle: "Connected", meta: meta),
                                      renderer: "device.connect", startedAt: now))
            }
        case "devconsent":
            settings[Settings.deviceAccessAsked] = false
            if !settings[Settings.deviceAccessGranted] { offerDeviceAccess(for: "oraimo SpaceBuds 2") }
        case "airdrop":
            store.upsert(Activity(id: "devices.airdrop", kind: .connection, category: .devices, lifetime: .transient(seconds: 5), style: .banner,
                                  content: .init(title: "Trip photos.zip", subtitle: "from iPhone", meta: ["count": "1"]),
                                  actions: [ActivityAction(id: "open", title: "Open", symbol: "arrow.up.forward.app", role: .primary),
                                            ActivityAction(id: "reveal", title: "Show", symbol: "folder", role: .secondary)],
                                  renderer: "airdrop.received", startedAt: now))
        case "airplay":
            store.upsert(Activity(id: "devices.airplay.peek", kind: .connection, category: .devices, lifetime: .transient(seconds: 3), style: .banner,
                                  content: .init(title: "Playing on Living Room", meta: ["device": "Living Room", "transport": "airPlay"]),
                                  renderer: "airplay.out", startedAt: now))
        default: return false
        }
        return true
    }
}
#endif
