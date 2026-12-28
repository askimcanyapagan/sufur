import Foundation
import Testing
@testable import SufurCore

private func feed(_ tags: String...) -> Data {
    let items = tags.map { #"{"tag_name":"\#($0)","draft":false,"prerelease":true,"assets":[]}"# }
    return Data("[\(items.joined(separator: ","))]".utf8)
}

@Test func findsNewerVersion() throws {
    let newer = try UpdateCheck.newerVersion(than: "0.9.0", in: feed("v0.2.0", "v0.10.0", "v0.9.1"))
    #expect(newer == "0.10.0")   // compared as numbers, not as text
}

@Test func reportsNothingWhenCurrent() throws {
    let same = try UpdateCheck.newerVersion(than: "0.2.0", in: feed("v0.1.0", "v0.2"))
    let ahead = try UpdateCheck.newerVersion(than: "1.0", in: feed("v0.9.9"))
    #expect(same == nil)
    #expect(ahead == nil)
}

@Test func ignoresDraftsAndOtherTags() throws {
    let data = Data(#"[{"tag_name":"v9.0","draft":true},{"tag_name":"nightly","draft":false},{"tag_name":"v0.1.0","draft":false}]"#.utf8)
    let newer = try UpdateCheck.newerVersion(than: "0.1.0", in: data)
    #expect(newer == nil)
}

@Test func failsInsteadOfClaimingUpToDate() async {
    #expect(throws: (any Error).self) { try UpdateCheck.newerVersion(than: "0.1.0", in: Data("[]".utf8)) }
    #expect(throws: (any Error).self) { try UpdateCheck.newerVersion(than: "0.1.0", in: Data("{}".utf8)) }
    #expect(throws: (any Error).self) { try UpdateCheck.newerVersion(than: "", in: feed("v0.1.0")) }
    let missing = URL(fileURLWithPath: "/nonexistent/releases.json")
    await #expect(throws: (any Error).self) { try await UpdateCheck.newerVersion(than: "0.1.0", feed: missing) }
}

@Test func comparesRememberedVersion() {
    #expect(UpdateCheck.isVersion("0.10.0", newerThan: "0.9.1"))
    #expect(!UpdateCheck.isVersion("0.2.2", newerThan: "0.2.2"))
    #expect(!UpdateCheck.isVersion("broken", newerThan: "0.2.2"))
}

@Test func checksAtMostOnceADay() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    #expect(UpdateCheck.isDue(last: nil, now: now))
    #expect(!UpdateCheck.isDue(last: now.addingTimeInterval(-3600), now: now))
    #expect(UpdateCheck.isDue(last: now.addingTimeInterval(-86400), now: now))
    #expect(UpdateCheck.isDue(last: now.addingTimeInterval(3600), now: now))
}
