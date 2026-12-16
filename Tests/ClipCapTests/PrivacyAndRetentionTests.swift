import GRDB
import XCTest
@testable import ClipCapCore

final class SensitiveTextDetectorTests: XCTestCase {
    /// Built at run time so secret scanners don't flag this file.
    private func fake(_ prefix: String, _ count: Int) -> String {
        prefix + String(repeating: "a1B2", count: count / 4 + 1).prefix(count)
    }

    func testDetectsAPIKeys() {
        let keys = [
            fake("sk-", 40),
            fake("ghp_", 36),
            "AKIA" + "ABCDEFGHIJKLMNOP",
            fake("AIza", 35),
            "export TOKEN=" + fake("glpat-", 20),
            "-----BEGIN RSA " + "PRIVATE KEY-----\nMIIE",
        ]
        for key in keys {
            XCTAssertEqual(SensitiveTextDetector.match(key), .apiKey, key)
        }
    }

    func testDetectsCardNumbers() {
        XCTAssertEqual(SensitiveTextDetector.match("4111 1111 1111 1111"), .cardNumber)
        XCTAssertEqual(SensitiveTextDetector.match("5555-5555-5555-4444"), .cardNumber)
        XCTAssertNil(SensitiveTextDetector.match("4111 1111 1111 1112"), "fails the checksum")
    }

    func testDetectsLoginCodes() {
        for code in ["123456", " 123 456\n", "123-456", "G-123456"] {
            XCTAssertEqual(SensitiveTextDetector.match(code), .loginCode, code)
        }
        for number in ["2026", "12345", "12345678", "Order 123456"] {
            XCTAssertNil(SensitiveTextDetector.match(number), number)
        }
    }

    func testDetectsPasswords() {
        for password in ["Rahul@123", "xK9#mQ2$vL7!", "Summer2026!"] {
            XCTAssertEqual(SensitiveTextDetector.match(password), .password, password)
        }
    }

    func testOrdinaryTextIsNotSensitive() {
        let harmless = [
            "Hello there, how are you?",
            "https://github.com/Rahulupadhyay02/ClipCap?tab=readme#Install1",
            "Rahul.K99@Example.com",
            "@Rahulupadhyay02",
            "#FF00aaCC",
            "react@18.2.0-Beta1",
            "Invoice-2026_Final.pdf",
            "273d22999f9c7ce35451d1c9a9d3793ffee91a33",
            "ClipCapCoreTests",
            "let x = Foo2(bar!)",
            "+91 98765 43210",
            "",
        ]
        for text in harmless {
            XCTAssertNil(SensitiveTextDetector.match(text), text)
        }
    }
}

final class CaptureRulesTests: XCTestCase {
    private let text = PasteboardSnapshot(changeCount: 1, types: ["t"], string: "hello")
    private let image = PasteboardSnapshot(changeCount: 1, types: ["i"], imageData: Data([1]))
    private let file = PasteboardSnapshot(changeCount: 1, types: ["f"], fileURLs: [URL(fileURLWithPath: "/tmp/a")])

    func testEachSwitchControlsItsOwnKind() {
        let noText = CaptureRules(saveText: false)
        XCTAssertFalse(noText.allows(text))
        XCTAssertTrue(noText.allows(image))
        XCTAssertTrue(noText.allows(file))

        XCTAssertFalse(CaptureRules(saveImages: false).allows(image))
        XCTAssertTrue(CaptureRules(saveImages: false).allows(text))
        XCTAssertFalse(CaptureRules(saveFiles: false).allows(file))
    }

    func testSensitiveTextSwitch() {
        let code = PasteboardSnapshot(changeCount: 1, types: ["t"], string: "123456")
        XCTAssertFalse(CaptureRules().allows(code))
        XCTAssertTrue(CaptureRules(skipSensitiveText: false).allows(code))
    }
}

final class RetentionTests: XCTestCase {
    private let now = Date()

    private func add(
        _ text: String,
        hoursAgo: Double,
        pinned: Bool = false,
        rtf: Data? = nil,
        to db: ClipDatabase
    ) throws -> ClipItem {
        try db.insertOrBump(ClipItem(
            kind: .text,
            text: text,
            rtfData: rtf,
            contentHash: Hashing.sha256(text),
            createdAt: now.addingTimeInterval(-hoursAgo * 3_600),
            isPinned: pinned
        )).item
    }

    func testDeletesOnlyExpiredClips() throws {
        let db = try ClipDatabase(url: nil)
        _ = try add("fresh", hoursAgo: 1, to: db)
        _ = try add("stale", hoursAgo: 9, to: db)
        _ = try add("stale pinned", hoursAgo: 9, pinned: true, to: db)

        let cutoff = try XCTUnwrap(Preferences.expiryCutoff(hours: 8, now: now))
        XCTAssertEqual(try db.deleteClips(olderThan: cutoff, includePinned: false).count, 1)
        XCTAssertEqual(try db.fetchAll().map(\.text), ["fresh", "stale pinned"])

        XCTAssertEqual(try db.deleteClips(olderThan: cutoff, includePinned: true).count, 1)
        XCTAssertEqual(try db.fetchAll().map(\.text), ["fresh"])
    }

    func testUsingAClipRestartsItsTimer() throws {
        let db = try ClipDatabase(url: nil)
        let item = try add("reused", hoursAgo: 20, to: db)
        try db.touch(id: try XCTUnwrap(item.id), at: now)
        XCTAssertTrue(try db.deleteClips(olderThan: now.addingTimeInterval(-3_600), includePinned: true).isEmpty)
    }

    func testNeverMeansNever() {
        XCTAssertNil(Preferences.expiryCutoff(hours: 0))
    }

    func testDeleteLastHourKeepsOlderAndPinnedClips() throws {
        let db = try ClipDatabase(url: nil)
        _ = try add("recent", hoursAgo: 0.5, to: db)
        _ = try add("recent pinned", hoursAgo: 0.6, pinned: true, to: db)
        _ = try add("older", hoursAgo: 2, to: db)
        XCTAssertEqual(try db.deleteUnpinned(since: now.addingTimeInterval(-3_600)).count, 1)
        XCTAssertEqual(try db.fetchAll().map(\.text), ["recent pinned", "older"])
    }

    // MARK: Previews

    func testHistoryHoldsPreviewsButPasteGetsEverything() throws {
        let db = try ClipDatabase(url: nil)
        let long = String(repeating: "x", count: ClipDatabase.previewLength + 500)
        let rtf = Data("{\\rtf1}".utf8)
        let id = try XCTUnwrap(try add(long, hoursAgo: 0, rtf: rtf, to: db).id)

        let preview = try XCTUnwrap(try db.fetchAll().first)
        XCTAssertEqual(preview.text?.count, ClipDatabase.previewLength)
        XCTAssertNil(preview.rtfData)

        // Pinning and reusing a clip must not write the shortened copy back.
        try db.setPinned(id: id, pinned: true)
        try db.touch(id: id)
        _ = try db.bumpExisting(hash: preview.contentHash)
        let full = try XCTUnwrap(try db.fetch(id: id))
        XCTAssertEqual(full.text, long)
        XCTAssertEqual(full.rtfData, rtf)
    }

    func testSearchReachesTextBeyondThePreview() throws {
        let db = try ClipDatabase(url: nil)
        let long = String(repeating: "x ", count: ClipDatabase.previewLength) + "Needle"
        let id = try XCTUnwrap(try add(long, hoursAgo: 0, to: db).id)
        let ids = try db.longClipIDs(matching: SearchQuery("needle"))
        XCTAssertEqual(ids, [id])
        XCTAssertTrue(try db.longClipIDs(matching: SearchQuery("missing")).isEmpty)

        let items = try db.fetchAll()
        XCTAssertTrue(ClipStore.filter(items, query: "needle", filter: .all, pinnedOnTop: false).isEmpty)
        XCTAssertEqual(
            ClipStore.filter(items, query: "needle", filter: .all, pinnedOnTop: false, alsoMatching: ids).count, 1
        )
    }

    // MARK: Unreadable clips

    /// A clip saved by a newer ClipCap must not hide the rest of the history,
    /// and its image must survive the launch clean-up.
    func testUnknownClipKindIsSkippedAndKeepsItsImage() throws {
        let db = try ClipDatabase(url: nil)
        _ = try add("normal", hoursAgo: 1, to: db)
        try db.dbQueue.write { database in
            try database.execute(
                sql: "INSERT INTO clip (kind, imagePath, contentHash, createdAt) VALUES (?, ?, ?, ?)",
                arguments: ["hologram", "future.png", "future", Date()]
            )
        }
        XCTAssertEqual(try db.fetchAll().map(\.text), ["normal"])
        XCTAssertEqual(try db.referencedImageNames(), ["future.png"])
    }
}
