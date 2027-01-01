import SwiftUI
import PNDesign

/// The live step line (AGENTS.md §6.2): at most 4 changes a second, 150 ms cross-fade.
/// A burst of steps shows the newest once the 250 ms window passes, never a stale one.
struct ActivityLine: View {
    let text: String
    var font: Font = PN.Font.caption()
    var color: Color = PN.Palette.textSecondary
    @State private var shown: String?
    @State private var lastChange = Date.distantPast
    @State private var pending: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .leading) {
            Text(shown ?? text)
                .font(font).foregroundStyle(color).lineLimit(1)
                .id(shown ?? text)
                .transition(.opacity)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: shown)
        .onChange(of: text, initial: true) { _, new in schedule(new) }
        .onDisappear { pending?.cancel() }
    }

    private func schedule(_ new: String) {
        guard new != shown else { return }
        let wait = 0.25 - Date().timeIntervalSince(lastChange)
        pending?.cancel()
        if shown == nil || wait <= 0 {
            shown = new
            lastChange = Date()
            return
        }
        pending = Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            shown = new
            lastChange = Date()
        }
    }
}
