import AppKit
import PNCore
import PNSettings

/// One-time permission set-up (F8 onboarding step 3, Figma › Settings v2 · 10).
/// Shown once, on the first launch that needs it; later only from Settings › Privacy or
/// `pulsenotch://setup`. Opening it never grants anything: the user answers each macOS prompt.
extension AppDelegate {
    func makeSetupWindow() -> SetupWindowController {
        let w = SetupWindowController(store: settings)
        w.setup.onChange = { [weak self] in self?.permissionsChanged() }
        return w
    }

    func showPermissionSetup() {
        setupWindow.show()
    }

    func showPermissionSetupIfNeeded() {
        guard !settings[Settings.permissionsSetupShown] else { return }
        let setup = setupWindow.setup
        setup.refresh()
        // Everything already answered (e.g. an update of an app that was set up before): skip it.
        guard !setup.nothingToAsk else { settings[Settings.permissionsSetupShown] = true; return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            self?.showPermissionSetup()
        }
    }

    /// Starts whatever was just allowed, without waiting for a relaunch.
    func permissionsChanged() {
        applyHUDSuppression()
        applyDeviceSettings()
        calendar.reload()
    }
}
