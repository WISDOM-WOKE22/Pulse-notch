import SwiftUI
import AppKit
import PNCore
import PNDesign

// MARK: 05 Controls

struct ControlsTab: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    @Environment(SettingsContext.self) private var context

    var body: some View {
        SettingsPageScroll {
            Card(title: "Gestures") {
                VStack(alignment: .leading, spacing: 0) {
                    SRow("interaction.openTrigger", icon: AnyView(IconTile(symbol: "cursorarrow", tint: PN.Palette.running))) {
                        NSwitch(isOn: Binding(get: { store[Settings.openTrigger] == .hover }, set: { on in
                            store.saving(Settings.openTrigger, model) { $0 == .hover ? "Open on hover" : "Click to open" }.wrappedValue = on ? .hover : .click
                        }), label: "Open on hover")
                    }
                    SRow("interaction.hoverShows", dimmed: store[Settings.openTrigger] != .hover) {
                        SPill(key: Settings.hoverShows, options: [(.strip, "Strip"), (.island, "Whole island")], noun: "Hover shows")
                            .disabled(store[Settings.openTrigger] != .hover)
                    }
                    .padding(.leading, 40)
                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Delay").font(.system(size: 12)).foregroundStyle(NC.secondary)
                                Spacer()
                                Text(seconds(store[Settings.hoverDelayMs])).font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(NC.primary)
                            }
                            SSlider(value: store.binding(Settings.hoverDelayMs).double, range: 0...1000, step: 50, minLabel: "Instant", maxLabel: "1 s") {
                                context.pulseIsland(); model.saved("Hover delay · \(seconds(store[Settings.hoverDelayMs]))")
                            }
                        }
                        .disabled(store[Settings.openTrigger] != .hover)
                        .id("interaction.hoverDelayMs")
                        HoverTryTarget(hoverDelay: store[Settings.hoverDelayMs], closeDelay: store[Settings.closeDelayMs],
                                       hoverEnabled: store[Settings.openTrigger] == .hover)
                    }
                    .padding(.leading, 40).padding(.bottom, 12)
                }
                SToggle(Settings.haptics, icon: AnyView(IconTile.plain("hand.tap")))
            }

            FoldCard(card: .gestures, id: "interaction.moreGestures", icon: AnyView(IconTile.plain("hand.draw"))) {
                EmptyView()
            } content: {
                SliderRow(id: "interaction.closeDelayMs", value: store.binding(Settings.closeDelayMs).double, range: 0...2000, step: 100,
                          readout: seconds(store[Settings.closeDelayMs]), minLabel: "Instant", maxLabel: "2 s") {
                    context.pulseIsland(); model.saved("Close delay · \(seconds(store[Settings.closeDelayMs]))")
                }
                SToggle(Settings.hoverPrePulse, dimmed: store[Settings.openTrigger] != .hover)
                SToggle(Settings.openPeekOnHover)
                SToggle(Settings.swipeToOpenClose)
                SToggle(Settings.swipeToSkipTracks)
                SToggle(Settings.twoFingerQuickMenu)
                SToggle(Settings.scrollForVolume)
                SToggle(Settings.escClosesIsland)
            }

            Card(title: "Shortcuts", detail: SettingsCatalog.row("shortcuts.global")?.detail, id: "shortcuts.global") {
                ForEach(ShortcutAction.allCases, id: \.self) { a in
                    SRow(label: a.title) { ShortcutField(action: a) }
                }
            }

            FoldCard(card: .otherKeys, id: "shortcuts.permission", icon: AnyView(IconTile.plain("keyboard"))) {
                EmptyView()
            } content: {
                fixed("Allow", ["⌘", "↩"])
                fixed("Deny", ["⌘", "⌫"])
                fixed("Answer in the terminal", ["⌘", "T"])
                fixed("Previous / next request", ["↑", "↓"])
                fixed("Play / pause", ["Space"], id: "shortcuts.open")
                fixed("Previous / next track", ["←", "→"])
                fixed("Show lyrics", ["L"])
                fixed("Close the island", ["esc"])
            }

            Card(title: "Alerts", detail: "When the island should stay quiet.") {
                SToggle(Settings.quietWhenFrontmost, icon: AnyView(IconTile.plain("eye.slash")))
                SToggle(Settings.respectFocus, icon: AnyView(IconTile(symbol: "moon.fill", tint: NC.brand)))
                SRow("alerts.remindAfterMinutes", icon: AnyView(IconTile.plain("bell.badge"))) {
                    SMenu(selection: store.saving(Settings.remindAfterMinutes, model) { $0 == 0 ? "Reminders off" : "Remind after \($0) min" },
                          options: [(0, "Never"), (1, "After 1 min"), (2, "After 2 min"), (5, "After 5 min")])
                }
            }

            SoundsCard()
        }
    }

    private func seconds(_ ms: Int) -> String { ms == 0 ? "Instant" : String(format: "%.1f s", Double(ms) / 1000) }

    private func fixed(_ label: String, _ caps: [String], id: String? = nil) -> some View {
        SRow(label: label, id: id) { Keycaps(caps: caps) }
    }
}

// MARK: 06 Privacy

struct PrivacyTab: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    @Environment(SettingsContext.self) private var context
    @State private var perms = PermissionStatus()
    @State private var importPreview: ImportPreview?
    @State private var fileError: String?

    var body: some View {
        SettingsPageScroll {
            hero

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Permissions").font(.system(size: 15, weight: .semibold)).foregroundStyle(NC.primary)
                        Text(SettingsCatalog.row("privacy.permissions")?.detail ?? "").font(.system(size: 11)).foregroundStyle(NC.secondary)
                    }
                    Spacer(minLength: 8)
                    PillButton(title: "Set up permissions…") { context.openPermissionSetup() }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    PermissionCard(symbol: "accessibility", title: "Accessibility", use: "Volume HUD and shortcuts", state: perms.accessibility, pane: .accessibility)
                    PermissionCard(symbol: "dot.radiowaves.left.and.right", title: "Bluetooth", use: "Device batteries", state: perms.bluetooth, pane: .bluetooth)
                    PermissionCard(symbol: "calendar", title: "Calendars", use: "Your next meeting", state: perms.calendars, pane: .calendars)
                    PermissionCard(symbol: "mic", title: "Microphone", use: "Identify song", state: perms.microphone, pane: .microphone)
                    PermissionCard(symbol: "terminal", title: "Automation", use: "Album art, jump to terminal", state: nil, pane: .automation)
                }
            }
            .padding(16)
            .background(CardBackground())
            .id("privacy.permissions")

            Card(title: "Screen sharing") {
                SToggle(Settings.hideWhileSharing, icon: AnyView(IconTile.plain("rectangle.on.rectangle.slash")))
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Agent history").font(.system(size: 15, weight: .semibold)).foregroundStyle(NC.primary)
                    Text(SettingsCatalog.row("privacy.clearHistory")?.detail ?? "").font(.system(size: 11)).foregroundStyle(NC.secondary)
                }
                Spacer()
                ConfirmButton(title: "Clear agent history", symbol: "trash", kind: .danger, question: "Clear agent history?",
                              message: "Steps, commands and messages from every session are removed from memory. Running agents keep running.",
                              confirm: "Clear") { context.clearAgentHistory(); model.saved("Agent history cleared") }
            }
            .padding(16)
            .background(CardBackground())
            .overlay(model.flashRow == "privacy.clearHistory" ? RoundedRectangle(cornerRadius: 18).strokeBorder(NC.brand, lineWidth: 2) : nil)
            .id("privacy.clearHistory")

            FoldCard(card: .developer, id: "developer.section", icon: AnyView(IconTile.plain("chevron.left.forwardslash.chevron.right"))) {
                EmptyView()
            } content: {
                SRow("general.settingsFile") {
                    HStack(spacing: 6) {
                        PillButton(title: "Export…", action: exportSettings)
                        PillButton(title: "Import…", action: importSettings)
                    }
                }
                SRow("general.restore") {
                    ConfirmButton(title: "Restore…", question: "Restore default settings?",
                                  message: "Every setting goes back to how it was when you installed PulseNotch. Agent hooks, connected sources and the API token are kept.",
                                  confirm: "Restore") { store.restoreDefaults(); model.saved("Defaults restored") }
                }
                if !context.simulations.isEmpty {
                    SRow("developer.simulate") {
                        Menu {
                            ForEach(context.simulations, id: \.self) { s in Button(s) { context.simulate(s) } }
                        } label: {
                            Text("Simulate").font(.system(size: 12, weight: .semibold)).foregroundStyle(NC.primary)
                                .padding(.horizontal, 13).frame(height: 28)
                                .background(Capsule().fill(Color.white.opacity(0.1)))
                        }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    }
                }
                SRow("developer.logs") { PillButton(title: "Open Console") { context.showLogs() } }
            }

            about
        }
        .onAppear { perms.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in perms.refresh() }
        .sheet(item: $importPreview) { p in ImportSheet(preview: p) { apply in
            if apply, (try? store.applyImport(p.data)) != nil { model.saved("Settings imported") }
            importPreview = nil
        } }
        .alert("Couldn't read that file", isPresented: Binding(get: { fileError != nil }, set: { if !$0 { fileError = nil } })) {
            Button("OK") {}
        } message: { Text(fileError ?? "") }
    }

    private var hero: some View {
        HStack(alignment: .top, spacing: 14) {
            IconTile(symbol: "lock.shield.fill", tint: PN.Palette.done, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text("Everything stays on this Mac").font(.system(size: 15, weight: .semibold)).foregroundStyle(NC.primary)
                Text("Agent commands, file paths, messages and song titles live in memory only. Nothing leaves your Mac unless you turn it on, like lyrics or finding missing covers.")
                    .font(.system(size: 12)).foregroundStyle(NC.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [PN.Palette.done.opacity(0.16), PN.Palette.done.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(PN.Palette.done.opacity(0.25)))
        )
    }

    private var about: some View {
        HStack(spacing: 12) {
            AppMark().frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("PulseNotch").font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                Text("Version \(context.version)\(context.build.isEmpty ? "" : " (\(context.build))")")
                    .font(.system(size: 11)).foregroundStyle(NC.secondary)
            }
            .id("about.version")
            Spacer()
            Menu {
                Text("Icons: Hugeicons (MIT), Lobe Icons (MIT), Simple Icons (CC0)")
                Text("Lyrics: LRCLIB")
                Text("Covers: iTunes Search API, only if you turn it on")
            } label: {
                Text("Acknowledgements").font(.system(size: 12, weight: .semibold)).foregroundStyle(NC.brand)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .id("about.acknowledgements")
        }
        .padding(.horizontal, 4).padding(.vertical, 4)
    }

    private func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "PulseNotch Settings.json"
        guard panel.runModal() == .OK, let url = panel.url, let data = try? store.exportJSON() else { return }
        if (try? data.write(to: url, options: .atomic)) != nil { model.saved("Settings exported") }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        do {
            importPreview = ImportPreview(data: data, changes: try store.previewImport(data))
        } catch SettingsError.newerSchema(let found, let supported) {
            fileError = "It was made by a newer PulseNotch (settings version \(found); this one reads up to \(supported))."
        } catch {
            fileError = "It isn't a PulseNotch settings file."
        }
    }
}

/// A permission as a small card: what it's for and whether it's allowed (Figma › Permission card).
struct PermissionCard: View {
    let symbol: String
    let title: String
    let use: String
    /// nil: macOS doesn't tell apps (Automation is asked per app).
    let state: PermissionStatus.State?
    let pane: PermissionLinks.Pane

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(NC.primary).frame(height: 24)
                Spacer(minLength: 4)
                switch state {
                case .allowed: Chip(text: "Allowed", color: PN.Palette.done, dot: true)
                case .denied: Button { PermissionLinks.open(pane) } label: { Chip(text: "Off · Open", color: PN.Palette.error, dot: true) }.buttonStyle(.plain)
                case .notAsked: Chip(text: "Not asked", dot: true)
                case nil: PillButton(title: "Open Settings") { PermissionLinks.open(pane) }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                Text(use).font(.system(size: 11)).foregroundStyle(NC.secondary).lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.04))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(NC.hairline)))
        .accessibilityElement(children: .combine)
    }
}


/// Controls › Sounds (F22, Figma Settings v2 · 09). Sounds follow peeks, so everything that keeps
/// the island quiet keeps it silent too.
struct SoundsCard: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model

    var body: some View {
        let off = !store[Settings.playSounds]
        Card(title: "Sounds", detail: "Played with a peek, never while you're in the agent's window or in a Focus.") {
            SToggle(Settings.playSounds, icon: AnyView(IconTile.plain("speaker.wave.2")))
            SRow("sounds.set", dimmed: off) {
                Pill(selection: Binding(get: { store[Settings.soundSet] }, set: { new in
                    let old = (store[Settings.soundSet], store[Settings.eventSounds])
                    store[Settings.soundSet] = new
                    store[Settings.eventSounds] = AlertSounds.preset(new)
                    play(AlertSounds.preset(new)["needsYou"] ?? "Glass")
                    model.saved("Sound set · \(new.rawValue.capitalized)") {
                        store[Settings.soundSet] = old.0; store[Settings.eventSounds] = old.1
                    }
                }), options: [(.soft, "Soft"), (.classic, "Classic"), (.minimal, "Minimal")], compact: true)
            }
            SliderRow(id: "sounds.volume", value: store.binding(Settings.soundVolume), range: 0...1, step: 0.05,
                      readout: "\(Int((store[Settings.soundVolume] * 100).rounded())) %", minLabel: "Quiet", maxLabel: "Loud", dimmed: off) {
                play(store[Settings.eventSounds]["needsYou"] ?? "Glass")
                model.saved("Sound volume · \(Int((store[Settings.soundVolume] * 100).rounded())) %")
            }
            ForEach([("needsYou", "Needs you"), ("finished", "Finished"), ("failed", "Failed")], id: \.0) { id, title in
                SRow(label: title, id: id == "needsYou" ? "sounds.events" : nil, dimmed: off) {
                    HStack(spacing: 6) {
                        SMenu(selection: soundBinding(id, title), options: AlertSounds.systemSounds.map { ($0, $0) })
                        Button { play(soundBinding(id, title).wrappedValue) } label: {
                            Image(systemName: "play.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(NC.primary)
                                .frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(0.08)))
                        }
                        .buttonStyle(PressStyle()).accessibilityLabel("Play \(title) sound")
                    }
                }
            }
        }
    }

    private func soundBinding(_ id: String, _ title: String) -> Binding<String> {
        Binding(get: { store[Settings.eventSounds][id] ?? AlertSounds.preset(.soft)[id] ?? "Glass" },
                set: { new in
                    let old = store[Settings.eventSounds]
                    var m = old; m[id] = new
                    store[Settings.eventSounds] = m
                    play(new)
                    model.saved("\(title) sound · \(new)") { store[Settings.eventSounds] = old }
                })
    }

    private func play(_ name: String) {
        guard let s = NSSound(named: NSSound.Name(name))?.copy() as? NSSound else { return }
        s.volume = Float(store[Settings.soundVolume])
        s.play()
    }
}
