import SwiftUI
import PNCore

/// Every token and control on one dark surface, for side-by-side checks against Figma.
/// Shown from the debug menu (`Design Gallery…`) and in Xcode previews.
public struct DesignGallery: View {
    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PN.Space.xl) {
                section("Status") {
                    HStack(spacing: PN.Space.lg) {
                        ForEach([ActivityStatus.running, .needsInput, .done, .error, .idle], id: \.self) { s in
                            VStack(spacing: 6) {
                                StatusIndicator(s, size: 14)
                                Text(StatusIndicator.label(s)).font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
                            }
                        }
                    }
                }
                section("Buttons") {
                    HStack(spacing: PN.Space.sm) {
                        PillButton("Deny", role: .glass, keycap: "⌘⌫") {}
                        PillButton("Terminal", symbol: "terminal", role: .glass) {}
                        PillButton("Allow", role: .allow, keycap: "⌘↩") {}
                        PillButton("Join", symbol: "video.fill", role: .join) {}
                    }
                    HStack(spacing: PN.Space.sm) {
                        IconButton("backward.fill", label: "Previous") {}
                        IconButton("pause.fill", label: "Pause", size: 36) {}
                        IconButton("forward.fill", label: "Next") {}
                        Keycap("esc"); Keycap("⌃⌥Space"); Badge("1 of 3"); Badge("2", tint: PN.Palette.needsInput)
                    }
                }
                section("Progress") {
                    ProgressBar(value: 0.62).frame(width: 220)
                    ProgressBar(value: 0.3, tint: PN.Palette.running).frame(width: 220)
                }
                section("Type") {
                    Text("Claude Code needs your permission").font(PN.Font.moduleTitle()).foregroundStyle(PN.Palette.textPrimary)
                    Text("Edit SessionStore.swift").font(PN.Font.body()).foregroundStyle(PN.Palette.textSecondary)
                    Text("npm test -- --watch=false").font(PN.Font.mono()).foregroundStyle(PN.Palette.textSecondary)
                    Text("Needs you").font(PN.Font.overline()).tracking(0.8).textCase(.uppercase).foregroundStyle(PN.Palette.textTertiary)
                    Text("8:05").font(PN.Font.numeral(22)).foregroundStyle(PN.Palette.textPrimary)
                }
                section("Surfaces") {
                    HStack(spacing: PN.Space.sm) {
                        swatch("island", PN.Palette.island)
                        swatch("glass", PN.Palette.glassStrong)
                        swatch("elevated", PN.Palette.elevated)
                        swatch("inset", PN.Palette.inset)
                        swatch("allow", PN.Palette.allow)
                        swatch("focus", PN.Palette.focus)
                    }
                    Text("Keyboard-selected row").font(PN.Font.body()).foregroundStyle(.white)
                        .padding(PN.Space.md).frame(width: 260, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: PN.Radius.row, style: .continuous).fill(PN.Palette.selected))
                        .pnFocusRing(true)
                }
            }
            .padding(PN.Space.xl)
        }
        .frame(minWidth: 560, minHeight: 620)
        .background(LinearGradient(colors: [.black, PN.Palette.graphite], startPoint: .top, endPoint: .bottom))
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: PN.Space.md) {
            Text(title).font(PN.Font.overline()).tracking(0.8).textCase(.uppercase).foregroundStyle(PN.Palette.textTertiary)
            content()
        }
    }

    private func swatch(_ name: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: PN.Radius.button, style: .continuous).fill(color)
                .frame(width: 56, height: 40)
                .overlay(RoundedRectangle(cornerRadius: PN.Radius.button, style: .continuous).strokeBorder(PN.Palette.hairline))
            Text(name).font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
        }
    }
}

#Preview { DesignGallery() }
