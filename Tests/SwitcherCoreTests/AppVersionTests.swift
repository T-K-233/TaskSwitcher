import Testing
@testable import SwitcherCore

@Suite("App version") struct AppVersionTests {
    @Test(arguments: [("0.2.0", "0.2.1"), ("0.2.9", "0.2.10"), ("0.9.9", "1.0"), ("0.2", "0.2.1")])
    func laterReleaseIsNewer(older: String, newer: String) throws {
        let (older, newer) = (try #require(AppVersion(older)), try #require(AppVersion(newer)))
        #expect(older < newer)
        #expect(!(newer < older))
        #expect(older != newer)
    }

    @Test(arguments: [("v0.2.1", "0.2.1"), ("1.0", "1.0.0")])
    func sameReleaseIsEqual(first: String, second: String) throws {
        #expect(try #require(AppVersion(first)) == #require(AppVersion(second)))
    }

    @Test func descriptionHasNoTagPrefix() {
        #expect(AppVersion("v0.2.1")?.description == "0.2.1")
    }

    @Test(arguments: ["", "v", "latest", "1..2", "1.2-beta", "1.-2"])
    func otherTextIsNotAVersion(text: String) {
        #expect(AppVersion(text) == nil)
    }
}
