import SwiftUI

/// Sendable wrapper so the request can live in the SwiftUI environment.
public struct KeyboardRequest: Sendable {
    public let run: @MainActor @Sendable () -> Void
    public init(_ run: @escaping @MainActor @Sendable () -> Void) { self.run = run }
    @MainActor public func callAsFunction() { run() }
}
