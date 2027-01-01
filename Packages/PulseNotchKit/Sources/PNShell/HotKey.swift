import AppKit
import Carbon.HIToolbox

/// A system-wide hotkey (Carbon `RegisterEventHotKey`: needs no permission, unlike event taps).
@MainActor
public final class HotKey {
    private nonisolated(unsafe) static var handlers: [UInt32: @MainActor () -> Void] = [:]
    private nonisolated(unsafe) static var installed = false
    private static var nextID: UInt32 = 1
    private nonisolated(unsafe) var ref: EventHotKeyRef?
    private let id: UInt32

    /// `keyCode` is a virtual key (kVK_*); modifiers are Carbon flags (controlKey, optionKey, shiftKey, cmdKey).
    public init?(keyCode: Int, modifiers: Int, handler: @escaping @MainActor () -> Void) {
        Self.installIfNeeded()
        id = Self.nextID
        Self.nextID += 1
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: OSType(0x504E4F54), id: id),
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr, let hotKeyRef else { return nil }
        ref = hotKeyRef
        Self.handlers[id] = handler
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        let id = self.id
        Task { @MainActor in HotKey.handlers[id] = nil }
    }

    private static func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.handlers[id]?() } }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
