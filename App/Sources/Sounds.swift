import AppKit
import PNCore

/// Plays a sound when a new peek appears (F22). Agent and command sounds follow Controls › Alerts ›
/// Play sounds; device sounds follow their own switch (off by default, SETTINGS S05).
@MainActor
final class AlertSoundPlayer {
    private let store: NotchStateStore
    private let settings: SettingsStore
    private var lastPeek: String?
    private var lastPlayed = Date.distantPast

    init(store: NotchStateStore, settings: SettingsStore) {
        self.store = store
        self.settings = settings
        lastPeek = store.resolution.peekOwner?.id
        track()
    }

    private func track() {
        withObservationTracking { _ = store.resolution.peekOwner?.id } onChange: { [weak self] in
            Task { @MainActor in self?.peekChanged(); self?.track() }
        }
    }

    private func peekChanged() {
        let owner = store.resolution.peekOwner
        defer { lastPeek = owner?.id }
        guard let owner, owner.id != lastPeek, let event = AlertSounds.event(for: owner) else { return }
        // Several peeks in a burst (e.g. three agents finishing) make one sound.
        guard Date().timeIntervalSince(lastPlayed) > 1.5 else { return }
        let name: String
        switch event {
        case .device:
            guard settings[Settings.livePlaySounds] else { return }
            name = AlertSounds.deviceSound
        default:
            guard settings[Settings.playSounds] else { return }
            name = settings[Settings.eventSounds][event.rawValue] ?? AlertSounds.preset(.soft)[event.rawValue] ?? "Glass"
        }
        Self.play(name, volume: settings[Settings.soundVolume])
        lastPlayed = Date()
    }

    static func play(_ name: String, volume: Double) {
        guard let s = NSSound(named: NSSound.Name(name))?.copy() as? NSSound else { return }
        s.volume = Float(volume)
        s.play()
    }
}
