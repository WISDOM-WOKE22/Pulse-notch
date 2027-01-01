import Testing
import PNProtocol

@Suite("Command progress parsing (F14)")
struct ProgressParserTests {
    @Test("Percentages, bracketed counts and unit counts; newest segment wins", arguments: [
        ("Downloading… 42%", 0.42),
        ("\u{1B}[32m[ 75%]\u{1B}[0m Building CXX object", 0.75),
        ("10%\r20%\r35%", 0.35),
        ("   Building [=======>    ] 120/240: serde", 0.5),
        ("[3/10] Compiling foo.c", 0.3),
        ("Running 4/8 tests", 0.5),
        ("Testing 9 / 12", 0.75),
    ])
    func parses(text: String, expected: Double) throws {
        let p = try #require(ProgressParser.progress(in: text))
        #expect(abs(p - expected) < 0.001)
    }

    @Test("No false progress from dates, ratios without context or impossible values", arguments: [
        "Released on 12/31 with fixes", "ratio 3/4 kept", "150% of budget", "1/1", "nothing here",
    ])
    func ignores(text: String) {
        #expect(ProgressParser.progress(in: text) == nil)
    }

    @Test("Shell integration skips interactive programs")
    func shell() {
        #expect(ProgressParser.shouldReport("cargo build --release"))
        #expect(ProgressParser.shouldReport("RUST_LOG=debug cargo test"))
        #expect(!ProgressParser.shouldReport("vim notes.md"))
        #expect(!ProgressParser.shouldReport("/usr/bin/ssh host"))
        #expect(!ProgressParser.shouldReport("FOO=1 claude"))
        #expect(!ProgressParser.shouldReport("   "))
    }
}
