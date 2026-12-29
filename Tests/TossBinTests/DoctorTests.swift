import XCTest

@testable import TossBinCore

/// Every test runs on a scratch home and a scratch config, never the real
/// trash or the machine's config.
final class DoctorTests: XCTestCase {
    private let date = "2026-01-02"
    private var home = ""

    override func setUpWithError() throws {
        // The resolved spelling, because the deny-list compares resolved paths.
        let scratch = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath()
            .appendingPathComponent("toss-doctor-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        home = scratch.path
        let created = home
        addTeardownBlock {
            try? FileManager.default.removeItem(atPath: created)
        }
    }

    private func outcomes(config yaml: String? = nil) throws -> [String: Doctor.Outcome] {
        let path = home + "/config.yaml"
        if let yaml {
            try yaml.write(toFile: path, atomically: true, encoding: .utf8)
        }
        let checks = Doctor.run(configPath: path, home: home, date: date)
        return Dictionary(uniqueKeysWithValues: checks.map { ($0.name, $0.outcome) })
    }

    private func makeDirectory(_ relative: String) throws {
        try FileManager.default.createDirectory(
            atPath: home + "/" + relative, withIntermediateDirectories: true)
    }

    private func assertFailed(
        _ outcome: Doctor.Outcome?, containing text: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard case .failed(let cause) = outcome else {
            return XCTFail("\(String(describing: outcome)) is not a failure", file: file, line: line)
        }
        XCTAssertTrue(cause.contains(text), "\(cause) does not contain \(text)", file: file, line: line)
    }

    private func assertOK(
        _ outcome: Doctor.Outcome?, containing text: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard case .ok(let seen) = outcome else {
            return XCTFail("\(String(describing: outcome)) is not ok", file: file, line: line)
        }
        XCTAssertTrue(seen.contains(text), "\(seen) does not contain \(text)", file: file, line: line)
    }

    func testFreshHomePassesAndCreatesNothing() throws {
        let got = try outcomes()
        assertOK(got["config"], containing: "no file at")
        assertOK(got["protected-paths"], containing: "built-in list")
        assertOK(got["trash"], containing: "created on first use")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: home), [])
    }

    // MARK: - Config

    func testMalformedConfigFails() throws {
        assertFailed(try outcomes(config: "protected_paths: [unclosed")["config"], containing: "is ignored")
    }

    func testProtectedEntriesPassAndAMissingOneIsNamed() throws {
        try makeDirectory("backup")
        let got = try outcomes(config: "protected_paths: [\(home)/backup, \(home)/unmounted]")
        assertOK(got["config"], containing: "config.yaml")
        assertOK(got["protected-paths"], containing: "not there now: \(home)/unmounted")
    }

    func testRelativeEntryFails() throws {
        assertFailed(
            try outcomes(config: "protected_trees: [backup]")["protected-paths"],
            containing: "not an absolute path")
    }

    func testEntryBehindASymlinkedFolderFails() throws {
        try makeDirectory("real/backup")
        try FileManager.default.createSymbolicLink(
            atPath: home + "/link", withDestinationPath: home + "/real")
        assertFailed(
            try outcomes(config: "protected_paths: [\(home)/link/backup]")["protected-paths"],
            containing: "protects nothing")
    }

    // MARK: - Trash

    func testExistingTrashPasses() throws {
        try makeDirectory(".Trash/my-trash/\(date)")
        XCTAssertEqual(try outcomes()["trash"], .ok("\(home)/.Trash/my-trash/\(date)"))
    }

    func testSymlinkedTrashFails() throws {
        try makeDirectory(".Trash")
        try makeDirectory("elsewhere")
        try FileManager.default.createSymbolicLink(
            atPath: home + "/.Trash/my-trash", withDestinationPath: home + "/elsewhere")
        assertFailed(try outcomes()["trash"], containing: "is a symlink")
    }

    func testFileInPlaceOfTheTrashFails() throws {
        try "x".write(toFile: home + "/.Trash", atomically: true, encoding: .utf8)
        assertFailed(try outcomes()["trash"], containing: "is not a directory")
    }

    func testTrashThatCannotBeWrittenFails() throws {
        try makeDirectory(".Trash")
        let trash = home + "/.Trash"
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: trash)
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: trash)
        }
        assertFailed(try outcomes()["trash"], containing: "cannot write to \(trash)")
    }

    // MARK: - Output

    func testLines() {
        XCTAssertEqual(Doctor.Check(name: "trash", outcome: .ok("seen")).line, "ok trash (seen)")
        XCTAssertEqual(Doctor.Check(name: "trash", outcome: .failed("why")).line, "FAIL trash: why")
    }
}
