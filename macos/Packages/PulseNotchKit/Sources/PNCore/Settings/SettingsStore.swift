import Foundation
import Observation

public typealias SettingValue = Codable & Sendable & Equatable

/// A typed settings key with its default. All keys are declared in `Settings+Keys.swift`,
/// which mirrors SETTINGS.md §3.
public struct SettingKey<Value: SettingValue>: Sendable {
    public let name: String
    public let defaultValue: Value

    public init(_ name: String, default defaultValue: Value) {
        self.name = name
        self.defaultValue = defaultValue
    }
}

/// Type-erased key, used for export/import and "restore defaults".
public struct AnySettingKey: Sendable {
    public let name: String
    let encodedDefault: @Sendable () -> Data

    public init<V: SettingValue>(_ key: SettingKey<V>) {
        name = key.name
        encodedDefault = { (try? JSONEncoder.pn.encode(key.defaultValue)) ?? Data() }
    }
}

/// One row of an import preview.
public struct SettingsChange: Sendable, Equatable {
    public let key: String
    public let oldValue: JSONValue
    public let newValue: JSONValue
}

public enum SettingsError: Error, Equatable {
    case unreadableFile
    case newerSchema(found: Int, supported: Int)
}

/// Stores every setting in a `UserDefaults` suite. Changes apply at once (no Save button):
/// SwiftUI views observe the store, and services subscribe with `changes(of:)`.
@MainActor
@Observable
public final class SettingsStore {
    nonisolated public static let suiteName = "app.pulsenotch"
    nonisolated public static let currentSchemaVersion = 1
    nonisolated static let prefix = "pn."
    nonisolated static let schemaKey = "pn.schemaVersion"

    /// Bumped on every write so SwiftUI re-reads.
    public private(set) var revision = 0

    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored private let keys: [AnySettingKey]
    @ObservationIgnored private var subscribers: [String: [UUID: AsyncStream<Data>.Continuation]] = [:]

    /// - Parameters:
    ///   - migrations: schema version → migration that upgrades *to* that version.
    public init(defaults: UserDefaults? = nil,
                keys: [AnySettingKey] = Settings.all,
                migrations: [Int: @Sendable (UserDefaults) -> Void] = [:],
                schemaVersion: Int = SettingsStore.currentSchemaVersion) {
        self.defaults = defaults ?? UserDefaults(suiteName: Self.suiteName) ?? .standard
        self.keys = keys
        Self.migrate(self.defaults, to: schemaVersion, using: migrations)
    }

    // MARK: Read / write

    public subscript<V: SettingValue>(_ key: SettingKey<V>) -> V {
        get {
            _ = revision
            guard let data = defaults.data(forKey: Self.prefix + key.name),
                  let value = try? JSONDecoder().decode(V.self, from: data) else { return key.defaultValue }
            return value
        }
        set { write(newValue, for: key) }
    }

    public func write<V: SettingValue>(_ value: V, for key: SettingKey<V>) {
        guard let data = try? JSONEncoder.pn.encode(value) else { return }
        if defaults.data(forKey: Self.prefix + key.name) == data { return }
        defaults.set(data, forKey: Self.prefix + key.name)
        revision += 1
        subscribers[key.name]?.values.forEach { $0.yield(data) }
    }

    public func reset<V: SettingValue>(_ key: SettingKey<V>) { write(key.defaultValue, for: key) }

    /// Restores every registered key to its default.
    public func restoreDefaults() {
        for k in keys {
            defaults.removeObject(forKey: Self.prefix + k.name)
            let d = k.encodedDefault()
            subscribers[k.name]?.values.forEach { $0.yield(d) }
        }
        revision += 1
    }

    /// The current value, then every change. Services use this to react instantly.
    public func changes<V: SettingValue>(of key: SettingKey<V>) -> AsyncStream<V> {
        let id = UUID()
        let (raw, continuation) = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingNewest(1))
        subscribers[key.name, default: [:]][id] = continuation
        continuation.yield((try? JSONEncoder.pn.encode(self[key])) ?? Data())
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.subscribers[key.name]?[id] = nil }
        }
        return AsyncStream { out in
            let task = Task {
                for await data in raw {
                    out.yield((try? JSONDecoder().decode(V.self, from: data)) ?? key.defaultValue)
                }
                out.finish()
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Migrations

    nonisolated static func migrate(_ defaults: UserDefaults, to target: Int,
                                    using migrations: [Int: @Sendable (UserDefaults) -> Void]) {
        var version = defaults.integer(forKey: schemaKey)
        if version == 0 { version = 1; defaults.set(1, forKey: schemaKey) } // fresh install or v1
        while version < target {
            version += 1
            migrations[version]?(defaults)
            defaults.set(version, forKey: schemaKey)
        }
        // Unknown keys are never deleted, so a downgrade doesn't lose settings.
    }

    public var schemaVersion: Int { defaults.integer(forKey: Self.schemaKey) }

    // MARK: Export / import (no secrets: those live in the Keychain)

    public func exportJSON() throws -> Data {
        var values: [String: JSONValue] = [:]
        for k in keys {
            let data = defaults.data(forKey: Self.prefix + k.name) ?? k.encodedDefault()
            values[k.name] = try JSONDecoder().decode(JSONValue.self, from: data)
        }
        let file = SettingsFile(app: "PulseNotch", schemaVersion: schemaVersion, values: values)
        return try JSONEncoder.pnPretty.encode(file)
    }

    /// What an import would change. Nothing is written.
    public func previewImport(_ data: Data) throws -> [SettingsChange] {
        guard let file = try? JSONDecoder().decode(SettingsFile.self, from: data) else { throw SettingsError.unreadableFile }
        if file.schemaVersion > Self.currentSchemaVersion {
            throw SettingsError.newerSchema(found: file.schemaVersion, supported: Self.currentSchemaVersion)
        }
        let known = Dictionary(uniqueKeysWithValues: keys.map { ($0.name, $0) })
        return try file.values.keys.sorted().compactMap { name in
            guard let k = known[name], let newValue = file.values[name] else { return nil } // ignore unknown keys
            let oldData = defaults.data(forKey: Self.prefix + name) ?? k.encodedDefault()
            let oldValue = try JSONDecoder().decode(JSONValue.self, from: oldData)
            return oldValue == newValue ? nil : SettingsChange(key: name, oldValue: oldValue, newValue: newValue)
        }
    }

    /// Applies an import after the user has seen `previewImport`.
    @discardableResult
    public func applyImport(_ data: Data) throws -> [SettingsChange] {
        let changes = try previewImport(data)
        for c in changes {
            let encoded = try JSONEncoder.pn.encode(c.newValue)
            defaults.set(encoded, forKey: Self.prefix + c.key)
            subscribers[c.key]?.values.forEach { $0.yield(encoded) }
        }
        if !changes.isEmpty { revision += 1 }
        return changes
    }
}

struct SettingsFile: Codable {
    var app: String
    var schemaVersion: Int
    var values: [String: JSONValue]
}

extension JSONEncoder {
    static let pn: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()
    static let pnPretty: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted]
        return e
    }()
}
