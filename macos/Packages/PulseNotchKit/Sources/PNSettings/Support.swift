import SwiftUI
import AppKit
import AVFoundation
import CoreBluetooth
import EventKit
import ApplicationServices
import Carbon.HIToolbox
import PNCore
import PNDesign

// Logic shared by the tabs: import preview, priority names, shortcut recording, permissions.

struct ImportPreview: Identifiable {
    let id = UUID()
    let data: Data
    let changes: [SettingsChange]
}

/// Import shows what will change before anything is applied (SETTINGS §5).
struct ImportSheet: View {
    let preview: ImportPreview
    let done: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(preview.changes.isEmpty ? "Nothing to change" : "Import \(preview.changes.count) change\(preview.changes.count == 1 ? "" : "s")?")
                .font(.headline)
            Text(preview.changes.isEmpty ? "This file matches your current settings." : "Secrets are never in settings files, so tokens and keys stay as they are.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if !preview.changes.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(preview.changes, id: \.key) { c in
                            HStack(alignment: .firstTextBaseline) {
                                Text(SettingsCatalog.row(c.key)?.label ?? c.key).font(.system(size: 12))
                                Spacer()
                                Text("\(c.oldValue.short) → \(c.newValue.short)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
            HStack {
                Spacer()
                Button("Cancel") { done(false) }.keyboardShortcut(.cancelAction)
                if !preview.changes.isEmpty { Button("Import") { done(true) }.keyboardShortcut(.defaultAction) }
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

extension JSONValue {
    /// A compact one-line rendering for the import diff.
    var short: String {
        guard let data = try? JSONEncoder().encode(self), let s = String(data: data, encoding: .utf8) else { return "…" }
        return s.count > 36 ? String(s.prefix(35)) + "…" : s
    }
}


extension ActivityKind {
    var priorityTitle: String {
        switch self {
        case .systemFeedback: "Volume & brightness"
        case .agentNeedsInput: "Needs you"
        case .batteryCritical: "Critical battery"
        case .meetingSoon: "Calls & meetings"
        case .completed: "Finished"
        case .connection: "Devices"
        case .batteryLow: "Battery"
        case .nowPlaying: "Music"
        case .agentRunning: "Running"
        }
    }
    var priorityBlurb: String {
        switch self {
        case .agentNeedsInput: "Permissions, questions and failed commands"
        case .batteryCritical: "10 % and below"
        case .meetingSoon: "Starting in 2 minutes"
        case .completed: "Agents, commands and CI done"
        case .connection: "Connect, charging and full"
        case .batteryLow: "Low battery"
        case .nowPlaying: "Track changes"
        case .agentRunning: "Agents and commands in progress"
        default: ""
        }
    }
}


enum PermissionLinks {
    enum Pane: String {
        case accessibility = "Privacy_Accessibility"
        case calendars = "Privacy_Calendars"
        case bluetooth = "Privacy_Bluetooth"
        case microphone = "Privacy_Microphone"
        case automation = "Privacy_Automation"
        case files = "Privacy_FilesAndFolders"
        case focus = "Privacy_Focus"
    }
    static func open(_ pane: Pane) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)") {
            NSWorkspace.shared.open(url)
        }
    }
}


extension ShortcutAction {
    var title: String {
        switch self {
        case .toggleIsland: "Open or close the island"
        case .nextWaiting: "Next agent waiting"
        case .keyboardMode: "Keyboard mode"
        case .presenting: "Presenting mode"
        case .pauseHour: "Pause the island for 1 hour"
        case .identifySong: "Identify song"
        }
    }
}

enum ShortcutFormat {
    /// Keycap strings for a shortcut: ["⌃", "⌥", "Space"].
    static func caps(_ s: Shortcut) -> [String] {
        var out: [String] = []
        if s.modifiers & controlKey != 0 { out.append("⌃") }
        if s.modifiers & optionKey != 0 { out.append("⌥") }
        if s.modifiers & shiftKey != 0 { out.append("⇧") }
        if s.modifiers & cmdKey != 0 { out.append("⌘") }
        out.append(keyName(s.keyCode))
        return out
    }

    static func keyName(_ code: Int) -> String {
        switch code {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Delete: return "⌫"
        case kVK_Escape: return "esc"
        case kVK_Tab: return "⇥"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default:
            // F-key codes aren't in order (F1 = 122, F12 = 111), so look them up.
            let fKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
            if let i = fKeys.firstIndex(of: code) { return "F\(i + 1)" }
            // The character this key types on the current layout.
            guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
                  let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
            let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
            var dead: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var len = 0
            let status = data.withUnsafeBytes { raw -> OSStatus in
                guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
                return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                      OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
            }
            guard status == noErr, len > 0 else { return "?" }
            return String(utf16CodeUnits: chars, count: len).uppercased()
        }
    }

    /// Carbon modifier flags from an NSEvent.
    static func carbon(_ flags: NSEvent.ModifierFlags) -> Int {
        var m = 0
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.shift) { m |= shiftKey }
        if flags.contains(.command) { m |= cmdKey }
        return m
    }
}

/// Click to record: the field turns accent with "Press new shortcut…"; Esc cancels, ⌫ clears.
struct ShortcutField: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsContext.self) private var context
    let action: ShortcutAction
    @State private var recording = false
    @State private var monitor: Any?
    @State private var hint: String?
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        let current = store[Settings.shortcuts][action.rawValue]
        HStack(spacing: 6) {
            if recording, hint == nil { Text("Esc to cancel").font(.system(size: 11)).foregroundStyle(NC.secondary) }
            if let hint { Chip(text: hint, color: StatusColor.needsYou) }
            else if context.shortcutConflicts.contains(action), current != nil { Chip(text: "In use by another app", color: StatusColor.needsYou) }
            Button { recording ? stop() : start() } label: {
                Group {
                    if recording {
                        HStack(spacing: 6) {
                            Circle().fill(PN.Palette.error).frame(width: 6, height: 6)
                            Text("Press new keys…").font(.system(size: 12, weight: .semibold)).foregroundStyle(NC.primary)
                        }
                        .padding(.horizontal, 11).frame(height: 26)
                        .background(Capsule().fill(accent.opacity(0.3)))
                        .overlay(Capsule().strokeBorder(accent, lineWidth: 1.5))
                    } else if let current {
                        Keycaps(caps: ShortcutFormat.caps(current))
                    } else {
                        Text("Record shortcut").font(.system(size: 12, weight: .medium)).foregroundStyle(NC.primary)
                            .padding(.horizontal, 11).frame(height: 26)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(recording ? "Recording shortcut for \(action.title)" : "Shortcut for \(action.title)")
            .accessibilityValue(current.map { ShortcutFormat.caps($0).joined(separator: " ") } ?? "None")
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        hint = nil
        context.setShortcutsSuspended(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let code = Int(e.keyCode)
            let mods = ShortcutFormat.carbon(e.modifierFlags)
            if code == kVK_Escape && mods == 0 { stop(); return nil }
            if (code == kVK_Delete || code == kVK_ForwardDelete) && mods == 0 { set(nil); stop(); return nil }
            // A global shortcut needs ⌃, ⌥ or ⌘ (⇧ alone would eat typing).
            guard mods & (controlKey | optionKey | cmdKey) != 0 else { hint = "Add ⌃, ⌥ or ⌘"; return nil }
            let s = Shortcut(keyCode: code, modifiers: mods)
            if let other = store[Settings.shortcuts].first(where: { $0.key != action.rawValue && $0.value == s }),
               let a = ShortcutAction(rawValue: other.key) {
                hint = "Used by \(a.title)"
                return nil
            }
            set(s)
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        context.setShortcutsSuspended(false)
    }

    private func set(_ s: Shortcut?) {
        var all = store[Settings.shortcuts]
        all[action.rawValue] = s
        store[Settings.shortcuts] = all
    }
}


@MainActor
@Observable
final class PermissionStatus {
    enum State { case allowed, notAsked, denied }
    var accessibility: State = .notAsked
    var bluetooth: State = .notAsked
    var calendars: State = .notAsked
    var microphone: State = .notAsked

    func refresh() {
        accessibility = AXIsProcessTrusted() ? .allowed : .notAsked
        bluetooth = switch CBManager.authorization {
        case .allowedAlways: .allowed
        case .denied, .restricted: .denied
        default: .notAsked
        }
        calendars = switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .denied, .restricted, .writeOnly: .denied
        default: .notAsked
        }
        microphone = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .denied, .restricted: .denied
        default: .notAsked
        }
    }
}


enum HomePath {
    static func shorten(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

