import SwiftUI
import AppKit
import ApplicationServices
import PNCore
import PNDesign

// MARK: 03 Activities

/// One card per kind of activity: its main switch on the header, its options when opened.
struct ActivitiesTab: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    @Environment(SettingsContext.self) private var context
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        SettingsPageScroll {
            musicCard
            devicesCard
            batteryCard
            calendarCard

            FoldCard(card: .commands, id: "activities.commands", icon: AnyView(ActivityCategory.commands.tile)) {
                NSwitch(isOn: categoryBinding(.commands, store: store, model: model), label: "Commands")
            } content: {
                SRow("developer.cli", detail: "Wrap a command with pn run to follow it in the island. " +
                     (context.cliPath.map { "Installed at \(HomePath.shorten($0))." } ?? "Bundled with the app.")) {
                    PillButton(title: "Set up") { context.showOtherAgentsSetup() }
                }
                SRow("developer.mcp") { PillButton(title: "Set up") { context.showOtherAgentsSetup() } }
            }
            PriorityCard()

            Card(title: "Peeks") {
                SRow("activities.peekDuration") {
                    SPill(key: Settings.peekDuration, options: [(.short, "Short"), (.normal, "Normal"), (.long, "Long")], noun: "Peek length", compact: true)
                }
                SRow("activities.keepFinishedHours") {
                    SMenu(selection: store.saving(Settings.keepFinishedHours, model) { "Keep finished · \(Self.hours($0))" },
                          options: [(0.5, "30 minutes"), (1.0, "1 hour"), (4.0, "4 hours"), (24.0, "A day")])
                }
            }

            Card(title: "Two at once", detail: SettingsCatalog.row("activities.companionBubble")?.detail) {
                SToggle(Settings.companionBubble)
                SToggle(Settings.preferMusicInBubble, dimmed: !store[Settings.companionBubble])
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in trusted = AXIsProcessTrusted() }
    }

    // Music

    private var musicCard: some View {
        FoldCard(card: .music, id: "activities.music", icon: AnyView(ActivityCategory.music.tile)) {
            NSwitch(isOn: categoryBinding(.music, store: store, model: model), label: "Music")
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Sources").font(.system(size: 11, weight: .semibold)).foregroundStyle(NC.secondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(context.musicSources) { s in SourceCard(source: s) }
                }
                Text("Browsers and other apps show automatically.").font(.system(size: 11)).foregroundStyle(NC.tertiary)
            }
            .padding(.vertical, 10)
            .id("music.sources")
            SToggle(Settings.lyricsEnabled, id: "music.lyrics")
            if store[Settings.lyricsEnabled] { SToggle(Settings.lyricsInCompact) }
            SToggle(Settings.onlineCovers)
            SToggle(Settings.trackChangePeek)
            SToggle(Settings.upNextPeek)
            SToggle(Settings.youTubeMusicCompanion, id: "music.ytmCompanion")
            let ignored = store[Settings.ignoredMusicApps]
            if !ignored.isEmpty {
                ForEach(ignored, id: \.self) { id in
                    SRow(label: appName(id), detail: "Ignored · its sound never shows", id: "music.ignoredApps") {
                        PillButton(title: "Show again") { store[Settings.ignoredMusicApps] = ignored.filter { $0 != id } }
                    }
                }
            }
        }
    }

    private func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    // Devices

    private let deviceEvents: [(String, String, String)] = [
        ("airpods", "AirPods & headphones", "airpods"),
        ("bluetooth", "Other Bluetooth devices", "keyboard"),
        ("airplay", "AirPlay", "airplayaudio"),
        ("airdrop", "AirDrop", "arrow.down.circle"),
        ("focus", "Focus changes", "moon.fill"),
        ("songIdentified", "Song identified", "waveform"),
    ]

    private var devicesCard: some View {
        FoldCard(card: .devices, id: "activities.devices", icon: AnyView(ActivityCategory.devices.tile)) {
            NSwitch(isOn: categoryBinding(.devices, store: store, model: model), label: "Devices & batteries")
        } content: {
            if !store[Settings.deviceAccessGranted] {
                SRow(label: "Turn on device activities", detail: "AirPods, Bluetooth, AirDrop and Focus need your OK first.",
                     icon: AnyView(IconTile(symbol: "hand.raised.fill", tint: PN.Palette.needsInput, size: 24))) {
                    PillButton(title: "Turn on", kind: .accent) { context.grantDeviceAccess() }
                }
            }
            ForEach(deviceEvents, id: \.0) { id, title, symbol in
                SRow(label: title, id: id == "airpods" ? "live.modes" : nil,
                     icon: AnyView(Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(NC.secondary).frame(width: 22))) {
                    Pill(selection: modeBinding(id, title), options: [(.peek, "Peek"), (.silent, "Silent"), (.off, "Off")], compact: true)
                }
            }
            SToggle(Settings.liveRespectFocus)
            SToggle(Settings.liveOverFullScreen)
            SToggle(Settings.livePlaySounds)
            let hidden = store[Settings.hiddenDevices]
            ForEach(hidden, id: \.self) { address in
                SRow(label: context.deviceName(address) ?? "Bluetooth device", detail: "Hidden", id: "live.hiddenDevices") {
                    PillButton(title: "Show again") { store[Settings.hiddenDevices] = hidden.filter { $0 != address } }
                }
            }
        }
    }

    private func modeBinding(_ id: String, _ title: String) -> Binding<ActivityMode> {
        Binding(get: { store[Settings.liveActivityModes][id] ?? Settings.liveActivityModes.defaultValue[id] ?? .peek },
                set: { new in
                    let old = store[Settings.liveActivityModes]
                    var m = old; m[id] = new
                    store[Settings.liveActivityModes] = m
                    model.saved("\(title) · \(new.rawValue.capitalized)") { store[Settings.liveActivityModes] = old }
                })
    }

    static func hours(_ h: Double) -> String { h < 1 ? "30 minutes" : h >= 24 ? "a day" : h == 1 ? "1 hour" : "\(Int(h)) hours" }

    // Calendar (Figma Settings v2 · 09)

    private var calendarCard: some View {
        FoldCard(card: .calendar, id: "activities.calendar", icon: AnyView(ActivityCategory.calendar.tile)) {
            NSwitch(isOn: categoryBinding(.calendar, store: store, model: model), label: "Calendar")
        } content: {
            if context.calendarAccess != .granted {
                SRow("calendar.access", detail: context.calendarAccess == .denied
                        ? "Access is off. Turn it on in System Settings › Privacy › Calendars." : nil,
                     icon: AnyView(IconTile(symbol: "calendar", tint: PN.Palette.error, size: 24))) {
                    PillButton(title: context.calendarAccess == .denied ? "Open Settings" : "Allow", kind: .accent) { context.requestCalendarAccess() }
                }
            } else if !context.calendars.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Calendars · tap to hide one").font(.system(size: 11)).foregroundStyle(NC.secondary)
                    FlowLayout(spacing: 8) {
                        ForEach(context.calendars) { c in CalendarChip(row: c) }
                    }
                }
                .padding(.vertical, 10)
                .id("calendar.hidden")
            }
            SRow("calendar.leadMinutes") {
                SPill(key: Settings.meetingLeadMinutes, options: [(1, "1 min"), (2, "2 min"), (5, "5 min"), (10, "10 min")], noun: "Peek", compact: true)
            }
            SToggle(Settings.meetingJoinButton)
            SToggle(Settings.ignoreAllDay)
            SToggle(Settings.ignoreDeclined)
            SToggle(Settings.hideDuringCalls)
        }
    }

    // Battery & HUDs

    private var batteryCard: some View {
        FoldCard(card: .battery, id: "activities.battery", icon: AnyView(ActivityCategory.batteryAndHUDs.tile)) {
            NSwitch(isOn: categoryBinding(.batteryAndHUDs, store: store, model: model), label: "Battery & HUDs")
        } content: {
            SToggle(Settings.volumeHUD)
            SToggle(Settings.brightnessHUD)
            SToggle(Settings.keyboardBacklightHUD)
            SRow("huds.style") {
                SPill(key: Settings.hudStyle, options: [(.bar, "Bar"), (.ring, "Ring"), (.number, "Number")], noun: "HUD style", compact: true)
            }
            SRow("huds.suppressSystemHUD", detail: trusted ? "Catches the volume and brightness keys." : nil) {
                HStack(spacing: 8) {
                    if !trusted && store[Settings.suppressSystemHUD] {
                        PillButton(title: "Allow") { PermissionLinks.open(.accessibility) }
                    }
                    NSwitch(isOn: store.saving(Settings.suppressSystemHUD, model) { "Hide the macOS pop-ups · \($0 ? "On" : "Off")" },
                            label: "Hide the macOS pop-ups")
                }
            }
            SRow("battery.visibility") {
                SPill(key: Settings.batteryVisibility, options: [(.always, "Always"), (.whenLow, "When low"), (.never, "Never")],
                      noun: "Show battery", compact: true)
            }
            SToggle(Settings.keepCharging, dimmed: store[Settings.batteryVisibility] == .never)
            SRow("live.batteryLowPercent") {
                SMenu(selection: store.saving(Settings.batteryLowPercent, model) { "Low battery at \($0) %" },
                      options: [10, 15, 20, 25, 30].map { ($0, "\($0) %") })
            }
            SRow("live.batteryCriticalPercent") {
                SMenu(selection: store.saving(Settings.batteryCriticalPercent, model) { "Critical at \($0) %" },
                      options: [5, 7, 10, 15].map { ($0, "\($0) %") })
            }
            SToggle(Settings.fullyChargedNotice)
        }
    }
}

/// A music app as a small card: logo, name, and Connected or a Connect button (Figma › Sources).
struct SourceCard: View {
    @Environment(SettingsContext.self) private var context
    let source: SettingsContext.MusicSourceRow

    var body: some View {
        let connected = source.status == "Connected" || source.status == "Allowed"
        HStack(spacing: 9) {
            LogoTile(asset: source.logoAsset, fallback: "music.note", size: 28)
            Text(source.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(NC.primary).lineLimit(1)
            Spacer(minLength: 4)
            if connected {
                Chip(text: "Connected", color: PN.Palette.done, dot: true)
            } else {
                PillButton(title: "Connect") { context.connectMusicSource(source.id) }.help(source.status)
            }
        }
        .padding(.horizontal, 8).frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.04))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(NC.hairline)))
    }
}

/// "Who goes first": numbered chips you drag into order. "Needs you" is always first.
struct PriorityCard: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    @State private var target: ActivityKind?

    var body: some View {
        Card(title: "Who goes first", detail: SettingsCatalog.row("activities.priorityOrder")?.detail, id: "activities.priorityOrder") {
            FlowLayout(spacing: 8) {
                chip(.agentNeedsInput, index: 1, locked: true)
                ForEach(Array(movable.enumerated()), id: \.element) { i, k in chip(k, index: i + 2, locked: false) }
            }
            .padding(.top, 8).padding(.bottom, 4)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: movable)
            Text("“Needs you” always stays first, so a permission request is never hidden.")
                .font(.system(size: 11)).foregroundStyle(NC.tertiary).padding(.vertical, 8)
        }
    }

    private var movable: [ActivityKind] {
        PriorityOrder(store[Settings.priorityOrder]).reorderable.filter { $0 != .agentNeedsInput }
    }

    private func write(_ kinds: [ActivityKind]) {
        let old = store[Settings.priorityOrder]
        store[Settings.priorityOrder] = PriorityOrder([.agentNeedsInput] + kinds).reorderable
        model.saved("New order") { store[Settings.priorityOrder] = old }
    }

    private func move(_ kind: ActivityKind, before other: ActivityKind) {
        var list = movable
        guard let from = list.firstIndex(of: kind) else { return }
        list.remove(at: from)
        if let to = list.firstIndex(of: other) { list.insert(kind, at: to) } else { list.append(kind) }
        write(list)
    }

    private func nudge(_ kind: ActivityKind, by d: Int) {
        var list = movable
        guard let i = list.firstIndex(of: kind) else { return }
        let j = min(max(i + d, 0), list.count - 1)
        list.swapAt(i, j)
        write(list)
    }

    @ViewBuilder private func chip(_ k: ActivityKind, index: Int, locked: Bool) -> some View {
        let body = HStack(spacing: 7) {
            Image(systemName: locked ? "lock.fill" : "line.3.horizontal").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(locked ? PN.Palette.needsInput : NC.tertiary)
            Text("\(index)").font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(locked ? .black : NC.primary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(locked ? PN.Palette.needsInput : Color.white.opacity(0.12)))
            Text(k.priorityTitle).font(.system(size: 12, weight: .medium)).foregroundStyle(locked ? PN.Palette.needsInput : NC.primary)
        }
        .padding(.leading, 10).padding(.trailing, 12).frame(height: 32)
        .background(Capsule().fill(locked ? PN.Palette.needsInput.opacity(0.14) : Color.white.opacity(0.05)))
        .overlay(Capsule().strokeBorder(target == k ? NC.brand : locked ? PN.Palette.needsInput.opacity(0.5) : NC.hairline,
                                        lineWidth: target == k ? 2 : 1))
        .contentShape(Capsule())
        .help(k.priorityBlurb)

        if locked {
            body.accessibilityElement(children: .combine).accessibilityHint("Always first")
        } else {
            body
                .draggable(k.rawValue) {
                    Text(k.priorityTitle).font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Color(white: 0.2)))
                }
                .dropDestination(for: String.self) { items, _ in
                    defer { target = nil }
                    guard let raw = items.first, let kind = ActivityKind(rawValue: raw), kind != k else { return false }
                    move(kind, before: k)
                    return true
                } isTargeted: { on in target = on ? k : (target == k ? nil : target) }
                .accessibilityElement(children: .combine)
                .accessibilityHint("Position \(index). Use the actions to move it.")
                .accessibilityAction(named: "Move earlier") { nudge(k, by: -1) }
                .accessibilityAction(named: "Move later") { nudge(k, by: 1) }
        }
    }
}

// MARK: 04 Agents

struct AgentsTab: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    @Environment(SettingsContext.self) private var context

    var body: some View {
        SettingsPageScroll {
            Card(title: "Your agents", detail: SettingsCatalog.row("agents.modes")?.detail, id: "agents.modes") {
                ForEach(context.agents) { a in AgentRowView(agent: a) }
                SRow("agents.otherAgents", icon: AnyView(LogoTile(asset: nil, fallback: "sparkles"))) {
                    PillButton(title: "Set up") { context.showOtherAgentsSetup() }
                }
            }

            Card(title: "Usage") {
                SToggle(Settings.dailyUsage, icon: AnyView(IconTile.plain("gauge.with.dots.needle.67percent")))
                SRow("agents.claudeLimits", icon: AnyView(LogoTile(asset: "logo-claude-code", fallback: "sparkles"))) {
                    if context.claudeLimitsConnected {
                        PillButton(title: "Remove") { context.setUpClaudeLimits(false) }
                    } else {
                        PillButton(title: "Show limits…") { context.setUpClaudeLimits(true) }
                    }
                }
            }

            Card(title: "Approvals", detail: "Only for agents set to Decide.") {
                VStack(alignment: .leading, spacing: 10) {
                    SliderRow(id: "agents.decisionTimeoutSeconds", value: store.binding(Settings.decisionTimeoutSeconds).double,
                              range: 15...300, step: 15, readout: timeoutText, minLabel: "15 s", maxLabel: "5 min") {
                        context.onDecisionTimeoutChange(store[Settings.decisionTimeoutSeconds])
                        model.saved("Decision timeout · \(timeoutText)")
                    }
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark.shield").font(.system(size: 14, weight: .semibold)).foregroundStyle(PN.Palette.done)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Nothing is ever allowed on a timeout.").font(.system(size: 12, weight: .semibold)).foregroundStyle(PN.Palette.done)
                            Text("If you don't answer in time, the agent asks in its own terminal. Risky commands like rm -rf always need a second Allow.")
                                .font(.system(size: 11)).foregroundStyle(NC.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(PN.Palette.done.opacity(0.1))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PN.Palette.done.opacity(0.45))))
                    .padding(.bottom, 10)
                }
                SRow("agents.denyWithReason", icon: AnyView(IconTile.plain("text.bubble"))) { Chip(text: "Always on", color: PN.Palette.done) }
                SToggle(Settings.typeRepliesInTerminal, id: "agents.typeReplies", icon: AnyView(IconTile.plain("keyboard")))
            }

            FoldCard(card: .api, id: "agents.httpAPI", icon: AnyView(IconTile.plain("chevron.left.forwardslash.chevron.right"))) {
                NSwitch(isOn: store.saving(Settings.localHTTPAPI, model) { "Local API · \($0 ? "On" : "Off")" }, label: "Local API")
            } content: {
                SRow(label: "Address", dimmed: !store[Settings.localHTTPAPI]) {
                    Mono(text: "127.0.0.1:\(context.apiPort)")
                }
                SRow(label: "Token", detail: "Scripts send this with every request.", dimmed: !store[Settings.localHTTPAPI]) {
                    HStack(spacing: 6) {
                        Mono(text: maskedToken)
                        PillButton(title: "Copy example", symbol: "doc.on.doc") { context.copyAPIExample(); model.saved("Example copied") }
                        ConfirmButton(title: "New token", question: "Make a new token?", message: "Scripts using the old token stop working.",
                                      confirm: "Make new token") { context.rotateAPIToken(); model.saved("New token made") }
                    }
                }
            }
        }
        .onAppear { context.refreshAgents() }
    }

    private var timeoutText: String {
        let s = store[Settings.decisionTimeoutSeconds]
        return s < 60 ? "\(s) s" : s % 60 == 0 ? "\(s / 60) min" : "\(s / 60) min \(s % 60) s"
    }

    private var maskedToken: String {
        guard let t = context.apiTokenPreview(), t.count > 8 else { return "—" }
        return "\(t.prefix(3))••••••\(t.suffix(4))"
    }
}

struct Mono: View {
    let text: String
    var body: some View {
        Text(verbatim: text).font(.system(size: 12, design: .monospaced)).foregroundStyle(NC.primary)
            .padding(.horizontal, 9).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
    }
}

/// One agent: logo, name, a status line with a dot, and Off · Observe · Decide.
struct AgentRowView: View {
    @Environment(SettingsContext.self) private var context
    @Environment(SettingsModel.self) private var model
    let agent: SettingsContext.AgentRow

    var body: some View {
        let a = agent
        HStack(spacing: 12) {
            LogoTile(asset: a.logoAsset, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(a.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                HStack(spacing: 5) {
                    Circle().fill(status.1).frame(width: 6, height: 6)
                    Text(status.0).font(.system(size: 11)).foregroundStyle(NC.secondary)
                }
            }
            Spacer(minLength: 8)
            if a.unavailableReason != nil {
                EmptyView()
            } else if a.installed, a.needsUpdate {
                // Shows the exact change first, like Set up.
                PillButton(title: "Update…", kind: .primary) { context.setUpAgent(a.id, true) }
            } else if a.installed {
                Pill(selection: Binding(get: { a.mode }, set: { m in
                    context.setAgentMode(a.id, m)
                    model.saved("\(a.name) · \(m.rawValue.capitalized)")
                }), options: a.canDecide ? [(.off, "Off"), (.observe, "Observe"), (.decide, "Decide")] : [(.off, "Off"), (.observe, "Observe")],
                     compact: true)
                Menu {
                    Button("Run checks") { context.runChecks(a.id) }
                    Button("Reinstall hooks…") { context.setUpAgent(a.id, true) }
                    Divider()
                    Button("Remove hooks…") { context.setUpAgent(a.id, false) }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(NC.secondary)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("More for \(a.name)")
            } else {
                PillButton(title: "Set up", kind: .primary) { context.setUpAgent(a.id, true) }
            }
        }
        .padding(.vertical, 10)
        .opacity(a.unavailableReason != nil ? 0.45 : 1)
        .accessibilityElement(children: .contain)
    }

    private var status: (String, Color) {
        let a = agent
        if let r = a.unavailableReason { return (r, NC.tertiary) }
        if a.installed, a.needsUpdate { return ("Hooks need an update · approvals could stop early", PN.Palette.needsInput) }
        if a.installed {
            switch a.mode {
            case .off: return ("Hooks installed · off", NC.tertiary)
            case .observe: return (a.canDecide ? "Watching · you answer in the terminal" : "Watching · can't answer from here", PN.Palette.running)
            case .decide: return ("Answer permission requests from the notch", PN.Palette.done)
            }
        }
        return a.detected ? ("Found on this Mac · not set up", PN.Palette.needsInput) : ("Not found on this Mac", NC.tertiary)
    }
}


/// A calendar the user can hide or show again (tap).
private struct CalendarChip: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    let row: SettingsContext.CalendarRow

    var body: some View {
        let hidden = store[Settings.hiddenCalendars].contains(row.id)
        Button {
            let old = store[Settings.hiddenCalendars]
            store[Settings.hiddenCalendars] = hidden ? old.filter { $0 != row.id } : old + [row.id]
            model.saved("\(row.title) · \(hidden ? "Shown" : "Hidden")") { store[Settings.hiddenCalendars] = old }
        } label: {
            HStack(spacing: 8) {
                Circle().fill(Color(hex: UInt32(row.colorHex, radix: 16) ?? 0x0A84FF)).frame(width: 8, height: 8)
                Text(row.title).font(.system(size: 13, weight: .medium)).foregroundStyle(NC.primary)
            }
            .padding(.horizontal, 12).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(NC.hairline)))
            .opacity(hidden ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(row.title) calendar")
        .accessibilityValue(hidden ? "Hidden" : "Shown")
    }
}
