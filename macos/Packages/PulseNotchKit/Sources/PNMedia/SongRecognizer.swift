import Foundation
import ShazamKit
import AVFoundation
import PNCore

/// L14 "Recognising song" (LIVE_ACTIVITIES.md §4.5). Unbranded: our own waveform-search icon,
/// never the Shazam logo. Needs the microphone permission, asked on first use.
///
/// ⚠︎ ShazamKit catalog matching requires the app id to have the ShazamKit App Service enabled in
/// the Apple Developer portal. The ad-hoc signed debug build doesn't, so it reports `.failed`
/// with the framework's error until the app is signed with a provisioned Developer ID.
@MainActor
@Observable
public final class SongRecognizer {
    public enum State: Equatable, Sendable {
        case idle
        case listening
        case found(title: String, artist: String, artworkURL: URL?, appleMusicURL: URL?, webURL: URL?)
        case notFound
        case failed(String)
    }

    public static let activityID = "media.identify"
    public static let timeout: TimeInterval = 12

    public private(set) var state: State = .idle
    @ObservationIgnored public weak var sink: (any ActivitySink)?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var session: SHManagedSession?

    public init() {}

    public func toggle() { if state == .listening { cancel() } else { start() } }

    public func start() {
        cancel()
        task = Task { [weak self] in
            guard let self else { return }
            guard await Self.microphoneAllowed() else {
                self.finish(.failed("PulseNotch needs the microphone to recognise songs. Allow it in System Settings → Privacy → Microphone."))
                return
            }
            self.state = .listening
            self.publish()
            let session = SHManagedSession()
            self.session = session
            let result = await withTaskGroup(of: SHSession.Result?.self) { group in
                group.addTask { await session.result() }
                group.addTask {
                    try? await Task.sleep(for: .seconds(Self.timeout))
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
            session.cancel()
            guard !Task.isCancelled else { return }
            switch result {
            case .match(let m):
                let item = m.mediaItems.first
                self.finish(.found(title: item?.title ?? "Unknown song", artist: item?.artist ?? "",
                                   artworkURL: item?.artworkURL, appleMusicURL: item?.appleMusicURL, webURL: item?.webURL))
            case .noMatch, .none:
                self.finish(.notFound)
            case .error(let error, _):
                self.finish(.failed(error.localizedDescription))
            @unknown default:
                self.finish(.notFound)
            }
        }
    }

    public func cancel() {
        task?.cancel()
        session?.cancel()
        session = nil
        if state == .listening { state = .idle; sink?.remove(id: Self.activityID) }
    }

    private func finish(_ s: State) {
        state = s
        publish()
    }

    nonisolated static func microphoneAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    // MARK: Activity

    func publish() {
        guard let sink else { return }
        let base: (String, String?, [String: String], [ActivityAction], ActivityLifetime)
        switch state {
        case .idle:
            sink.remove(id: Self.activityID)
            return
        case .listening:
            base = ("Listening…", "Recognising song", ["phase": "listening"],
                    [ActivityAction(id: "cancel", title: "Cancel", role: .secondary)], .sticky)
        case .found(let title, let artist, let art, let music, let web):
            var actions = [ActivityAction(id: "copy", title: "Copy", symbol: "doc.on.doc", role: .secondary)]
            if music != nil || web != nil { actions.insert(ActivityAction(id: "open", title: "Open in Music", symbol: "arrow.up.right", role: .primary), at: 0) }
            base = (title, artist, ["phase": "found", "art": art?.absoluteString ?? "", "url": (music ?? web)?.absoluteString ?? ""],
                    actions, .transient(seconds: 6))
        case .notFound:
            base = ("Couldn't recognise that", nil, ["phase": "notFound"],
                    [ActivityAction(id: "retry", title: "Try again", role: .secondary)], .transient(seconds: 6))
        case .failed(let message):
            base = ("Can't recognise songs", message, ["phase": "failed"], [], .transient(seconds: 6))
        }
        // User-started, so it ranks with other user actions (priority 1–2, L14).
        sink.upsert(Activity(id: Self.activityID, kind: .systemFeedback, category: .music, lifetime: base.4, style: .banner,
                             content: .init(title: base.0, subtitle: base.1, symbol: "waveform.badge.magnifyingglass",
                                            status: state == .listening ? .running : .info, meta: base.2),
                             actions: base.3, renderer: "media.identify", startedAt: Date()))
    }

    /// Routes the activity's buttons (registered by the app for the `media.identify` prefix).
    public func handle(_ action: ActivityAction) {
        switch action.id {
        case "cancel": cancel()
        case "retry": start()
        case "copy":
            if case .found(let t, let a, _, _, _) = state {
                NSPasteboardHelper.copy(a.isEmpty ? t : "\(t) — \(a)")
            }
        case "open":
            if case .found(_, _, _, let music, let web) = state, let url = music ?? web { NSWorkspaceHelper.open(url) }
        default: break
        }
    }
}

import AppKit
enum NSPasteboardHelper {
    @MainActor static func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}
enum NSWorkspaceHelper {
    @MainActor static func open(_ url: URL) { NSWorkspace.shared.open(url) }
}
