import Foundation

/// Tokens of one request (or the sum of several), split by how they're billed.
public struct TokenTally: Hashable, Sendable {
    /// Input that wasn't in the cache.
    public var input = 0
    public var cacheWrite5m = 0
    public var cacheWrite1h = 0
    public var cacheRead = 0
    public var output = 0

    public init(input: Int = 0, cacheWrite5m: Int = 0, cacheWrite1h: Int = 0, cacheRead: Int = 0, output: Int = 0) {
        self.input = input; self.cacheWrite5m = cacheWrite5m; self.cacheWrite1h = cacheWrite1h
        self.cacheRead = cacheRead; self.output = output
    }

    /// New tokens: what was sent for the first time plus what was written. Cache reads are left out,
    /// because an agent re-reads the whole conversation on every step and they'd drown everything else.
    public var new: Int { input + cacheWrite5m + cacheWrite1h + output }
    /// Everything the model read for this request.
    public var prompt: Int { input + cacheWrite5m + cacheWrite1h + cacheRead }
}

/// Public API list prices in USD per million tokens (AGENTS.md §12), checked 1 Jan 2027:
/// https://platform.claude.com/docs/en/about-claude/pricing and https://developers.openai.com/api/docs/pricing
///
/// What we show is an estimate at these prices. On a subscription nothing is billed per token.
/// A model that isn't here has no price: its tokens count, its cost doesn't.
public struct TokenPrice: Hashable, Sendable {
    public var input, cacheWrite5m, cacheWrite1h, cacheRead, output: Double
    /// Requests whose prompt is longer than `above` pay these prices instead.
    public var longContext: LongContext?

    public struct LongContext: Hashable, Sendable {
        public var above: Int
        public var input, cacheWrite5m, cacheWrite1h, cacheRead, output: Double
    }

    public func cost(_ t: TokenTally) -> Double {
        if let l = longContext, t.prompt > l.above {
            return Self.sum(t, l.input, l.cacheWrite5m, l.cacheWrite1h, l.cacheRead, l.output)
        }
        return Self.sum(t, input, cacheWrite5m, cacheWrite1h, cacheRead, output)
    }

    private static func sum(_ t: TokenTally, _ i: Double, _ w5: Double, _ w1: Double, _ r: Double, _ o: Double) -> Double {
        (Double(t.input) * i + Double(t.cacheWrite5m) * w5 + Double(t.cacheWrite1h) * w1
            + Double(t.cacheRead) * r + Double(t.output) * o) / 1_000_000
    }

    /// The price of a model id as it appears in the logs ("claude-opus-5-5", "claude-opus-4-5-20251101", "gpt-6.2-sol").
    public static func of(model: String) -> TokenPrice? {
        var id = model.lowercased()
        if let bracket = id.firstIndex(of: "[") { id = String(id[..<bracket]) } // "…[1m]"
        if let p = table[id] { return p }
        // A dated snapshot costs the same as its alias.
        guard let dash = id.lastIndex(of: "-") else { return nil }
        let tail = id[id.index(after: dash)...]
        guard tail.count == 8, tail.allSatisfy(\.isNumber) else { return nil }
        return table[String(id[..<dash])]
    }

    /// Anthropic: cache writes are 1.25× (5 min) and 2× (1 h) the input price on every model.
    private static func claude(_ input: Double, _ output: Double, read: Double) -> TokenPrice {
        TokenPrice(input: input, cacheWrite5m: input * 1.25, cacheWrite1h: input * 2, cacheRead: read, output: output)
    }

    /// OpenAI: no charge for writing the cache; above 272 K prompt tokens input doubles and output is 1.5×.
    private static func openAI(_ input: Double, cached: Double, _ output: Double, long: Bool = true) -> TokenPrice {
        TokenPrice(input: input, cacheWrite5m: input, cacheWrite1h: input, cacheRead: cached, output: output,
                   longContext: long ? LongContext(above: 272_000, input: input * 2, cacheWrite5m: input * 2, cacheWrite1h: input * 2,
                                                   cacheRead: cached * 2, output: output * 1.5) : nil)
    }

    private static let haiku55 = TokenPrice(input: 0.10, cacheWrite5m: 0.125, cacheWrite1h: 0.20, cacheRead: 0.01, output: 0.50,
                                            longContext: LongContext(above: 100_000, input: 0.50, cacheWrite5m: 0.625, cacheWrite1h: 1,
                                                                     cacheRead: 0.05, output: 2.50))

    static let table: [String: TokenPrice] = [
        "claude-fable-5-2": claude(8, 40, read: 0.20), "claude-mythos-5-2": claude(8, 40, read: 0.20),
        "claude-fable-5-1": claude(10, 50, read: 0.25), "claude-mythos-5-1": claude(10, 50, read: 0.25),
        "claude-fable-5": claude(10, 50, read: 1), "claude-mythos-5": claude(10, 50, read: 1),
        "claude-opus-5-6": claude(4, 20, read: 0.20), "claude-opus-5-5": claude(4, 20, read: 0.20),
        "claude-opus-5": claude(5, 25, read: 0.50), "claude-opus-4-8": claude(5, 25, read: 0.50),
        "claude-opus-4-7": claude(5, 25, read: 0.50), "claude-opus-4-6": claude(5, 25, read: 0.50),
        "claude-opus-4-5": claude(5, 25, read: 0.50), "claude-opus-4-1": claude(15, 75, read: 1.50),
        "claude-sonnet-5-6": claude(2, 10, read: 0.10), "claude-sonnet-5-5": claude(2, 10, read: 0.10),
        "claude-sonnet-5": claude(2, 10, read: 0.20), "claude-sonnet-4-6": claude(3, 15, read: 0.30),
        "claude-sonnet-4-5": claude(3, 15, read: 0.30), "claude-haiku-5-5": haiku55,
        "claude-haiku-4-5": claude(1, 5, read: 0.10),

        "gpt-6.3-astra": openAI(8, cached: 0.40, 40), "gpt-6.2-astra": openAI(8, cached: 0.40, 40),
        "gpt-6-astra": openAI(10, cached: 1, 50), "gpt-6.2-sol": openAI(2, cached: 0.10, 10),
        "gpt-6.1-sol": openAI(2, cached: 0.10, 10), "gpt-6-sol": openAI(2, cached: 0.20, 10),
        "gpt-6.1-terra": openAI(1, cached: 0.05, 5), "gpt-6-luna": openAI(0.10, cached: 0.01, 0.50),
        "gpt-5.6-sol": openAI(5, cached: 0.50, 30), "gpt-5.6-terra": openAI(2, cached: 0.20, 12),
        "gpt-5.6-luna": openAI(0.20, cached: 0.02, 1.20), "gpt-5.5": openAI(5, cached: 0.50, 30),
        "gpt-5.4": openAI(2.50, cached: 0.25, 15), "gpt-5.4-mini": openAI(0.75, cached: 0.075, 4.50, long: false),
        "gpt-5.4-nano": openAI(0.20, cached: 0.02, 1.25, long: false), "gpt-5.3-codex": openAI(1.75, cached: 0.175, 14, long: false),
        "gpt-5.2": openAI(1.75, cached: 0.175, 14, long: false), "gpt-5.1": openAI(1.25, cached: 0.125, 10, long: false),
    ]
}
