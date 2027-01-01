import AppKit

/// The menu bar icon (F8). Its menu is the quick menu plus Demo, HUD suppression and updates.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private unowned let app: AppDelegate
    private var item: NSStatusItem?

    init(app: AppDelegate) {
        self.app = app
        super.init()
    }

    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "capsule.portrait.tophalf.filled", accessibilityDescription: "PulseNotch")
            item.button?.image?.isTemplate = true
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            self.item = item
        } else if !visible, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let built = QuickMenu.build(app: app, style: .menuBar)
        menu.removeAllItems()
        menu.autoenablesItems = false
        for i in built.items {
            built.removeItem(i)
            menu.addItem(i)
        }
    }
}
