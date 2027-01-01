import Foundation
import PNCore

/// Keychain-backed `TokenStore` (SETTINGS.md §5: secrets never go to UserDefaults or files).
public struct KeychainTokenStore: TokenStore {
    let keychain: Keychain

    public init(keychain: Keychain = Keychain()) { self.keychain = keychain }

    public func value(for account: String) -> String? {
        try? keychain.get(account)
    }

    public func setValue(_ value: String?, for account: String) {
        if let value { try? keychain.set(value, for: account) } else { try? keychain.delete(account) }
    }
}
