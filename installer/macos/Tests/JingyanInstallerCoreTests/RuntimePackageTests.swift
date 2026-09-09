import Darwin
import Foundation
import XCTest
@testable import JingyanInstallerCore

final class RuntimePackageTests: XCTestCase {
    func testValidRuntimeListsFilesAndMatchesPythonCompatibleHash() throws {
        let temporary = try TemporaryDirectory()
        let root = try makeRuntime(in: temporary.url)

        let package = try RuntimePackage(url: root)

        XCTAssertEqual(
            package.files.map { relativePath(of: $0, from: root) },
            [
                "CAPTURE.md",
                "INSTALL.md",
                "SKILL.md",
                "agents/openai.yaml",
                "scripts/jingyan.py",
            ]
        )
        XCTAssertEqual(
            package.hash,
            "ba2c061fae3df98c4dead6eb840b952df410def92e064682b6ac68f3d36d5636"
        )
    }

    func testMissingRequiredRuntimeFileIsRejected() throws {
        let temporary = try TemporaryDirectory()
        let root = try makeRuntime(in: temporary.url)
        try FileManager.default.removeItem(at: root.appendingPathComponent("CAPTURE.md"))

        XCTAssertThrowsError(try RuntimePackage(url: root))
    }

    func testWrongSkillNameIsRejected() throws {
        let temporary = try TemporaryDirectory()
        let root = try makeRuntime(in: temporary.url)
        let manifest = root.appendingPathComponent("SKILL.md")
        let invalid = requiredRuntimeFiles["SKILL.md"]!.replacingOccurrences(
            of: "name: jingyan",
            with: "name: another-skill"
        )
        try Data(invalid.utf8).write(to: manifest)

        XCTAssertThrowsError(try RuntimePackage(url: root))
    }

    func testSecondRootEntrypointIsRejected() throws {
        let temporary = try TemporaryDirectory()
        let root = try makeRuntime(in: temporary.url)
        try Data("---\nid: duplicate\ntitle: Duplicate\nkind: solution\n---\n".utf8).write(
            to: root.appendingPathComponent("JINGYAN.md")
        )

        XCTAssertThrowsError(try RuntimePackage(url: root))
    }

    func testSymbolicLinkIsRejected() throws {
        let temporary = try TemporaryDirectory()
        let root = try makeRuntime(in: temporary.url)
        let target = temporary.url.appendingPathComponent("outside.txt")
        try Data("outside".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("linked.txt"),
            withDestinationURL: target
        )

        XCTAssertThrowsError(try RuntimePackage(url: root))
    }

    func testSpecialFileIsRejected() throws {
        let temporary = try TemporaryDirectory()
        let root = try makeRuntime(in: temporary.url)
        let fifo = root.appendingPathComponent("runtime.pipe")
        XCTAssertEqual(mkfifo(fifo.path, S_IRUSR | S_IWUSR), 0)

        XCTAssertThrowsError(try RuntimePackage(url: root))
    }
}
