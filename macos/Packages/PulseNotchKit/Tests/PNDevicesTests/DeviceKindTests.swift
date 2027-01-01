import Testing
@testable import PNDevices

@Suite("Device classifier")
struct DeviceKindTests {
    @Test("AirPods by name, Max uses headphones art")
    func airpods() {
        #expect(DeviceClassifier.classify(name: "Ana’s AirPods Pro") == .airpods(model: .pro))
        #expect(DeviceClassifier.classify(name: "AirPods") == .airpods(model: .standard))
        let max = DeviceClassifier.classify(name: "AirPods Max")
        #expect(max == .airpods(model: .max))
        #expect(max.art == .headphones)
        #expect(DeviceKind.airpods(model: .pro).art == .earbudsWithCase)
        #expect(DeviceKind.airpods(model: .pro).hasCase)
        #expect(!max.hasCase)
        #expect(max.modeKey == "airpods")
    }

    @Test("Renamed AirPods fall back to Apple product ids; USB vendor 0x05AC doesn't count")
    func productID() {
        #expect(DeviceClassifier.classify(name: "Beans", vendorID: 0x004C, productID: 0x2014) == .airpods(model: .pro))
        #expect(DeviceClassifier.classify(name: "Beans", vendorID: 0x004C, productID: 0x200A) == .airpods(model: .max))
        #expect(DeviceClassifier.classify(name: "Beans", vendorID: 0x05AC, productID: 0x2014) == .other)
    }

    @Test("Non-Apple devices get brand-neutral art, never the AirPods case", arguments: [
        ("oraimo SpaceBuds 2", DeviceKind.earbuds), ("oraimo FreePods 4", .earbuds), ("OEB-E104D", .earbuds),
        ("oraimo Riff 2", .earbuds), ("Galaxy Buds2 Pro", .earbuds), ("Soundcore Liberty 4", .earbuds),
        ("Nothing Ear (2)", .earbuds), ("WF-1000XM5", .earbuds), ("JBL Tune 230NC TWS", .earbuds),
        ("WH-1000XM5", .headphones), ("Bose QuietComfort 45", .headphones), ("JBL Tune 510BT", .headphones),
        ("oraimo BoomPop 2", .headphones), ("JBL Flip 6", .speaker), ("UE BOOM 3", .speaker), ("SoundLink Flex", .speaker),
        ("Boom Speaker", .speaker), ("8BitDo Pro 2", .gameController),
    ])
    func nonApple(name: String, kind: DeviceKind) {
        let k = DeviceClassifier.classify(name: name)
        #expect(k == kind, "\(name)")
        #expect(k.art != .earbudsWithCase && k.art != .headphones)
    }

    @Test("Art per kind")
    func artPerKind() {
        #expect(DeviceKind.earbuds.art == .stemEarbuds && DeviceKind.earbuds.hasCase)
        #expect(DeviceKind.headphones.art == .genericHeadphones)
        #expect(DeviceKind.speaker.art == .speaker)
        #expect(DeviceKind.keyboard.art == .keyboard)
        #expect(DeviceKind.mouse.art == .mouse)
        #expect(DeviceKind.trackpad.art == .trackpad)
        #expect(DeviceKind.gameController.art == .controller)
        #expect(DeviceKind.other.art == .glyphTile)
    }

    @Test("Earbud case style from the name", arguments: [
        ("oraimo SpaceBuds 2", DeviceKind.Art.roundSlideEarbuds), ("oraimo SpacePods", .roundSlideEarbuds),
        ("oraimo FreePods 4", .roundSlideEarbuds), ("oraimo FreePods 3", .stemEarbuds), ("oraimo Riff 2", .stemEarbuds),
        ("Soundcore Liberty 4", .stemEarbuds), ("Galaxy Buds2 Pro", .genericEarbuds), ("WF-1000XM5", .genericEarbuds),
        ("QCY T13", .genericEarbuds), ("Some TWS", .stemEarbuds),
    ])
    func earbudStyle(name: String, art: DeviceKind.Art) {
        #expect(DeviceKind.earbuds.art(name: name) == art, "\(name)")
        #expect(DeviceKind.speaker.art(name: name) == .speaker)
        #expect(DeviceKind.airpods(model: .pro).art(name: name) == .earbudsWithCase)
    }

    @Test("Magic accessories by name")
    func magic() {
        #expect(DeviceClassifier.classify(name: "Magic Keyboard with Touch ID") == .keyboard)
        #expect(DeviceClassifier.classify(name: "Magic Mouse") == .mouse)
        #expect(DeviceClassifier.classify(name: "Magic Trackpad") == .trackpad)
        #expect(DeviceClassifier.classify(name: "DualSense Wireless Controller") == .gameController)
        #expect(DeviceClassifier.classify(name: "Xbox Wireless Controller") == .gameController)
        #expect(DeviceClassifier.classify(name: "oraimo SpaceBuds 2") == .earbuds)
    }

    @Test("Class of device when the name says nothing")
    func classOfDevice() {
        let audio = BluetoothClass.majorAudio, per = BluetoothClass.majorPeripheral
        #expect(DeviceClassifier.classify(name: "X1", majorClass: audio, minorClass: 0x06) == .headphones)
        #expect(DeviceClassifier.classify(name: "X1", majorClass: audio, minorClass: 0x01) == .earbuds)
        #expect(DeviceClassifier.classify(name: "X1", majorClass: audio, minorClass: 0x05) == .speaker)
        #expect(DeviceClassifier.classify(name: "X1", majorClass: per, minorClass: 0x10) == .keyboard)
        #expect(DeviceClassifier.classify(name: "X1", majorClass: per, minorClass: 0x20) == .mouse)
        #expect(DeviceClassifier.classify(name: "X1", majorClass: per, minorClass: 0x02) == .gameController)
        #expect(DeviceClassifier.classify(name: "X1", majorClass: per, minorClass: 0x05) == .trackpad)
        #expect(DeviceClassifier.classify(name: "X1", majorClass: 0x02, minorClass: 0x03) == .other)
        #expect(DeviceClassifier.classify(name: "X1") == .other)
    }

    @Test("Meta values round-trip; mode keys")
    func meta() {
        let all: [DeviceKind] = [.airpods(model: .standard), .airpods(model: .pro), .airpods(model: .max), .headphones,
                                 .earbuds, .keyboard, .mouse, .trackpad, .gameController, .speaker, .other]
        for k in all { #expect(DeviceKind(metaValue: k.metaValue) == k) }
        #expect(DeviceKind.keyboard.modeKey == "bluetooth")
        #expect(DeviceKind.speaker.modeKey == "bluetooth")
        #expect(DeviceKind.headphones.modeKey == "airpods")
    }

    @Test("Address normalization")
    func address() {
        #expect(DeviceClassifier.normalize(address: "28-02-44-93-0d-6f") == "28:02:44:93:0D:6F")
        #expect(DeviceClassifier.normalize(address: "28:02:44:93:0D:6F") == "28:02:44:93:0D:6F")
    }

    @Test("Headset battery: one overall HFP level, parts only when reported")
    func headsetBattery() {
        let single = HeadsetBatteryReader.battery(single: 100, combined: nil, left: 0, right: 0, case: 0, headset: nil)
        #expect(single.main == 100 && single.left == nil && single.right == nil)
        let viaHeadset = HeadsetBatteryReader.battery(single: 0, combined: nil, left: nil, right: nil, case: nil, headset: 60)
        #expect(viaHeadset.main == 60)
        let parts = HeadsetBatteryReader.battery(single: 80, combined: nil, left: 70, right: 75, case: 40, headset: nil)
        #expect(parts.left == 70 && parts.right == 75 && parts.case == 40 && parts.main == nil)
        #expect(HeadsetBatteryReader.battery(single: 0, combined: 0, left: 0, right: 0, case: 0, headset: 0).isEmpty)
        let ps: [String: Any] = ["Name": "oraimo SpaceBuds 2", "Current Capacity": 90, "Max Capacity": 100, "Transport Type": "Bluetooth"]
        #expect(HeadsetBatteryReader.percent(fromPowerSource: ps, name: "oraimo SpaceBuds 2") == 90)
        #expect(HeadsetBatteryReader.percent(fromPowerSource: ps, name: "Other") == nil)
        #expect(HeadsetBatteryReader.percent(fromPowerSource: ["Name": "x", "Type": "InternalBattery", "Current Capacity": 50], name: "x") == nil)
    }

    @Test("Accessory power sources (verified shape from SpaceBuds 2): single and per-part")
    func powerSources() {
        let buds: [String: Any] = ["Accessory Category": "Headset", "Current Capacity": 100, "Max Capacity": 100,
                                   "Name": "oraimo SpaceBuds 2", "Part Identifier": "Single", "Transport Type": "Bluetooth", "Is Charging": false]
        let mac: [String: Any] = ["Name": "InternalBattery-0", "Type": "InternalBattery", "Current Capacity": 30]
        let b = HeadsetBatteryReader.battery(fromPowerSources: [mac, buds], name: "oraimo SpaceBuds 2")
        #expect(b.main == 100 && b.left == nil && b.charging.isEmpty)
        let parts: [[String: Any]] = [
            ["Name": "AirPods Pro", "Part Identifier": "Left", "Current Capacity": 80],
            ["Name": "AirPods Pro", "Part Identifier": "Right", "Current Capacity": 70],
            ["Name": "AirPods Pro", "Part Identifier": "Case", "Current Capacity": 40, "Is Charging": true],
        ]
        let p = HeadsetBatteryReader.battery(fromPowerSources: parts, name: "AirPods Pro")
        #expect(p.left == 80 && p.right == 70 && p.case == 40 && p.main == nil && p.charging == [.case])
    }

    @Test("bluetoothd power-source log: newest real level for the exact name")
    func powerSourceLog() {
        let log = """
        12:58:07.126 Publishing CBPowerSource Nm 'oraimo SpaceBuds 2', AcCa Headset, PaID Single, Battery -100%, Present yes
        12:58:07.127 Power source updated CBPowerSource Nm 'oraimo SpaceBuds 2', SID 1, PaID Single, Battery 90% (Discharging)
        12:58:07.128 Power source updated CBPowerSource Nm 'Other Buds', SID 2, Battery 40%
        12:58:09.000 Power source updated CBPowerSource Nm 'oraimo SpaceBuds 2', SID 1, PaID Single, Battery 100% (FullyCharged)
        """
        #expect(PowerSourceLogReader.level(in: log, name: "oraimo SpaceBuds 2") == 100)
        #expect(PowerSourceLogReader.level(in: log, name: "Other Buds") == 40)
        #expect(PowerSourceLogReader.level(in: log, name: "oraimo SpaceBuds") == nil)
        #expect(PowerSourceLogReader.level(in: "Nm 'x', Battery -100%", name: "x") == nil)
        let pods = """
        Nm 'My AirPods', PaID Left, Battery 80%
        Nm 'My AirPods', PaID Right, Battery 75%
        Nm 'My AirPods', PaID Case, Battery 40%
        """
        let b = PowerSourceLogReader.battery(in: pods, name: "My AirPods")
        #expect(b.left == 80 && b.right == 75 && b.case == 40 && b.main == nil)
    }
}
