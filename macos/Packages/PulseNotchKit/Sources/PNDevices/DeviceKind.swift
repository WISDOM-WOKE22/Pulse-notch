import Foundation

/// Which AirPods. Decides the art (case + buds, or over-ear for Max).
public enum AirPodsModel: String, Sendable, Codable, CaseIterable {
    case standard, pro, max
}

/// What a Bluetooth device is, for art, mode key and battery source (LIVE_ACTIVITIES L01–L06).
public enum DeviceKind: Sendable, Equatable, Hashable {
    case airpods(model: AirPodsModel)
    case headphones
    case earbuds
    case keyboard
    case mouse
    case trackpad
    case gameController
    case speaker
    case other

    /// How the renderer draws it (§4.1–4.2, Figma *Generic Device Art*). Apple art is used only
    /// for real AirPods; everything else gets brand-neutral graphite art, never a vendor logo.
    public enum Art: String, Sendable, CaseIterable {
        /// AirPods / AirPods Pro: white case with stem buds.
        case earbudsWithCase
        /// AirPods Max.
        case headphones
        /// Third-party round "bean" buds in a pebble case (Galaxy Buds2, Sony WF, QCY…).
        case genericEarbuds
        /// Round puck case with a sliding lid and a light ring (oraimo SpaceBuds / SpacePods / FreePods 4).
        case roundSlideEarbuds
        /// Stem buds in a flip-top pill case (most TWS: FreePods, Riff, Liberty, Redmi Buds…).
        case stemEarbuds
        /// Third-party over-ear headphones: graphite band + cups, sound arcs.
        case genericHeadphones
        /// Bluetooth speaker: driver cone thumps, rings radiate.
        case speaker
        /// Keyboard: keys light up left to right.
        case keyboard
        /// Mouse: wheel ticks, click ripple.
        case mouse
        /// Trackpad: two-finger touch ripple.
        case trackpad
        /// Game controller: wobble, face buttons light in turn.
        case controller
        /// Anything else: Bluetooth tile with radiating arcs.
        case glyphTile
    }

    public var art: Art {
        switch self {
        case .airpods(.max): .headphones
        case .airpods: .earbudsWithCase
        case .earbuds: .stemEarbuds
        case .headphones: .genericHeadphones
        case .speaker: .speaker
        case .keyboard: .keyboard
        case .mouse: .mouse
        case .trackpad: .trackpad
        case .gameController: .controller
        case .other: .glyphTile
        }
    }

    /// Audio devices use the "airpods" Live Activities mode, everything else "bluetooth".
    public var isAudio: Bool {
        switch self {
        case .airpods, .headphones, .earbuds, .speaker: true
        default: false
        }
    }

    /// Earbuds-style devices report Left / Right / Case batteries.
    public var isAirPods: Bool { if case .airpods = self { true } else { false } }

    public var hasCase: Bool { isEarbudArt(art) }

    func isEarbudArt(_ a: Art) -> Bool { [.earbudsWithCase, .genericEarbuds, .roundSlideEarbuds, .stemEarbuds].contains(a) }

    /// Art for a named device: third-party earbuds get the case shape their name suggests
    /// (Figma *Generic Device Art*: round slide, stem flip, bean pebble). Shapes only, never logos.
    public func art(name: String) -> Art {
        guard self == .earbuds else { return art }
        return DeviceClassifier.earbudStyle(name: name)
    }

    /// HID peripherals report their battery through IORegistry (`BatteryPercent`).
    public var isHID: Bool {
        switch self {
        case .keyboard, .mouse, .trackpad, .gameController: true
        default: false
        }
    }

    /// Key in `Settings.liveActivityModes`.
    public var modeKey: String {
        switch self {
        case .airpods, .headphones, .earbuds: "airpods"
        default: "bluetooth"
        }
    }

    /// Stable string for `Activity.content.meta["kind"]`:
    /// `airpods.standard` · `airpods.pro` · `airpods.max` · `headphones` · `earbuds` · `keyboard` ·
    /// `mouse` · `trackpad` · `gameController` · `speaker` · `other`.
    public var metaValue: String {
        switch self {
        case .airpods(let m): "airpods.\(m.rawValue)"
        case .headphones: "headphones"
        case .earbuds: "earbuds"
        case .keyboard: "keyboard"
        case .mouse: "mouse"
        case .trackpad: "trackpad"
        case .gameController: "gameController"
        case .speaker: "speaker"
        case .other: "other"
        }
    }

    public init?(metaValue: String) {
        switch metaValue {
        case "airpods.standard": self = .airpods(model: .standard)
        case "airpods.pro": self = .airpods(model: .pro)
        case "airpods.max": self = .airpods(model: .max)
        case "headphones": self = .headphones
        case "earbuds": self = .earbuds
        case "keyboard": self = .keyboard
        case "mouse": self = .mouse
        case "trackpad": self = .trackpad
        case "gameController": self = .gameController
        case "speaker": self = .speaker
        case "other": self = .other
        default: return nil
        }
    }
}

/// Bluetooth Class of Device values (Bluetooth Assigned Numbers, "Baseband").
/// `minor` is the 6-bit minor class as IOBluetooth's `deviceClassMinor` returns it.
public enum BluetoothClass {
    public static let majorComputer: UInt32 = 0x01
    public static let majorPhone: UInt32 = 0x02
    public static let majorAudio: UInt32 = 0x04
    public static let majorPeripheral: UInt32 = 0x05
    public static let majorWearable: UInt32 = 0x07
    public static let majorToy: UInt32 = 0x08

    // Audio/Video minor classes
    public static let audioHeadset: UInt32 = 0x01
    public static let audioHandsFree: UInt32 = 0x02
    public static let audioLoudspeaker: UInt32 = 0x05
    public static let audioHeadphones: UInt32 = 0x06
    public static let audioPortable: UInt32 = 0x07
    public static let audioCar: UInt32 = 0x08
    public static let audioHiFi: UInt32 = 0x0A

    // Peripheral minor: bits 4–5 = keyboard / pointing, bits 0–3 = device type.
    public static let peripheralKeyboardBit: UInt32 = 0x10
    public static let peripheralPointingBit: UInt32 = 0x20
    public static let peripheralJoystick: UInt32 = 0x01
    public static let peripheralGamepad: UInt32 = 0x02
    public static let peripheralDigitizer: UInt32 = 0x05
}

/// Pure classifier: name first (it's what the user sees and Apple names are reliable), then the
/// Apple product id, then the Bluetooth class of device. Unknown → `.other`.
public enum DeviceClassifier {
    /// Apple's Bluetooth SIG company id. (USB 0x05AC is also seen in `system_profiler` but is
    /// used by third-party devices too, so it doesn't count.)
    public static let appleBluetoothVendor = 0x004C

    /// Apple Bluetooth product ids for AirPods (community-documented, used only as a fallback
    /// when the user renamed the device so the name doesn't say "AirPods").
    public static let airPodsProducts: [Int: AirPodsModel] = [
        0x2002: .standard, 0x200F: .standard, 0x2013: .standard, 0x2019: .standard, 0x201B: .standard,
        0x200E: .pro, 0x2014: .pro, 0x2024: .pro, 0x2027: .pro,
        0x200A: .max, 0x201F: .max,
    ]

    /// Common non-Apple naming (brands, product lines, model codes). Order matters: specific
    /// product lines first, then generic words. Brands are only hints for the art, never shown as logos.
    static func nameHints(_ n: String) -> DeviceKind? {
        func any(_ words: [String]) -> Bool { words.contains { n.contains($0) } }
        // Speakers first: "JBL Flip", "Boom", "SoundLink", oraimo OBS-… codes.
        if any(["speaker", "soundlink", "boombox", "boom ", "partybox", "jbl flip", "jbl charge", "jbl go", "jbl clip",
                "jbl xtreme", "jbl pulse", "soundcore motion", "soundcore flare", "megaboom", "wonderboom", "srs-x", "obs-"])
            || n.hasSuffix(" boom") { return .speaker }
        // Earbuds: product lines and model codes (oraimo OEB-…), then generic words.
        if any(["buds", "pods", "earbud", "earphone", "in-ear", "tws", "true wireless", "wf-", "liberty", "elite ",
                "nothing ear", "ear (", "oeb-", "powerbeats", "beats fit", "beats flex", "studio buds", "airdots",
                "freebuds", "spacebuds", "freepods", "riff", "linkbuds", "momentum true"]) { return .earbuds }
        // Over-ear / on-ear headphones: product lines, model codes (oraimo OHP-…), generic words.
        if any(["headphone", "wh-", "quietcomfort", "qc35", "qc45", "beats solo", "beats studio",
                "momentum", "jbl tune", "jbl live", "soundcore life", "space one", "ohp-", "boompop", "over-ear", "on-ear"])
        { return .headphones }
        return nil
    }

    /// Case style for third-party earbuds, most specific first. Default: stem buds in a flip case.
    public static func earbudStyle(name: String) -> DeviceKind.Art {
        let n = name.lowercased()
        func any(_ words: [String]) -> Bool { words.contains { n.contains($0) } }
        if any(["spacebuds", "spacepods", "freepods 4", "freepods4", "oraimo space"]) { return .roundSlideEarbuds }
        if any(["galaxy buds2", "buds2", "buds fe", "buds+", "buds live", "wf-", "pixel buds", "qcy", "space a40",
                "life a", "wave buds", "galaxy buds pro"]) { return .genericEarbuds }
        return .stemEarbuds
    }

    public static func classify(name: String, majorClass: UInt32? = nil, minorClass: UInt32? = nil,
                                vendorID: Int? = nil, productID: Int? = nil) -> DeviceKind {
        let n = name.lowercased()
        if n.contains("airpods") {
            if n.contains("airpods max") { return .airpods(model: .max) }
            if n.contains("airpods pro") { return .airpods(model: .pro) }
            return .airpods(model: .standard)
        }
        if n.contains("trackpad") { return .trackpad }
        if n.contains("magic mouse") || n.hasSuffix(" mouse") || n == "mouse" || n.contains("mx master")
            || n.contains("mx anywhere") { return .mouse }
        if n.contains("keyboard") || n.contains("mx keys") { return .keyboard }
        if n.contains("controller") || n.contains("dualsense") || n.contains("dualshock")
            || n.contains("xbox") || n.contains("joy-con") || n.contains("gamepad") || n.contains("8bitdo") { return .gameController }
        if let k = nameHints(n) { return k }
        if vendorID == appleBluetoothVendor, let p = productID, let model = airPodsProducts[p] {
            return .airpods(model: model)
        }

        guard let major = majorClass, let minor = minorClass else { return .other }
        switch major {
        case BluetoothClass.majorAudio:
            switch minor {
            case BluetoothClass.audioHeadphones: return .headphones
            case BluetoothClass.audioHeadset, BluetoothClass.audioHandsFree: return .earbuds
            case BluetoothClass.audioLoudspeaker, BluetoothClass.audioPortable, BluetoothClass.audioHiFi: return .speaker
            default: return .other
            }
        case BluetoothClass.majorPeripheral:
            let type = minor & 0x0F
            if type == BluetoothClass.peripheralJoystick || type == BluetoothClass.peripheralGamepad { return .gameController }
            if type == BluetoothClass.peripheralDigitizer { return .trackpad }
            if minor & BluetoothClass.peripheralKeyboardBit != 0 { return .keyboard }
            if minor & BluetoothClass.peripheralPointingBit != 0 { return .mouse }
            return .other
        case BluetoothClass.majorToy:
            return minor == 0x05 ? .gameController : .other
        default:
            return .other
        }
    }

    /// Bluetooth addresses come as `28-02-44-93-0d-6f` (IOBluetooth) or `28:02:44:93:0D:6F`
    /// (system_profiler, IORegistry). Everything inside PNDevices uses the uppercase colon form,
    /// including `hiddenDevices`.
    public static func normalize(address: String) -> String {
        address.uppercased().replacingOccurrences(of: "-", with: ":").trimmingCharacters(in: .whitespaces)
    }
}
