import Foundation
import XCTest
@testable import ScrubKit

final class ScrubKitTests: XCTestCase {
    var root: String!

    override func setUpWithError() throws {
        root = NSTemporaryDirectory() + "scrub-tests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: root)
    }

    /// Creates a file with `bytes` of content and an optional age in days.
    func file(_ rel: String, bytes: Int = 10, daysOld: Double = 0) throws {
        let path = root + "/" + rel
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path, contents: Data(repeating: 65, count: bytes))
        let date = Date(timeIntervalSinceNow: -daysOld * 86_400)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
    }

    func testFindsBuildOutputOnlyWithItsMarker() throws {
        try file("shop/package.json", daysOld: 90)
        try file("shop/node_modules/react/index.js", bytes: 50_000)
        try file("rusty/Cargo.toml", daysOld: 5)
        try file("rusty/target/debug/rusty", bytes: 20_000)
        try file("notes/target/plan.md")                      // no Cargo.toml or pom.xml: a real folder
        try file("notes/build/output.pdf")                    // no Gradle file: a real folder
        try file("pkg/Package.swift", daysOld: 40)
        try file("pkg/.build/debug/x", bytes: 4000)

        let found = Scanner().scan([root])
        XCTAssertEqual(Set(found.map { ($0.path as NSString).lastPathComponent }), ["node_modules", "target", ".build"])
        XCTAssertEqual(Set(found.map(\.ecosystem)), ["node", "rust", "swift"])
        XCTAssertFalse(found.contains { $0.path.contains("notes") })
    }

    func testDoesNotDescendIntoMatches() throws {
        try file("app/package.json")
        try file("app/node_modules/dep/package.json")
        try file("app/node_modules/dep/node_modules/inner/index.js")
        let found = Scanner().scan([root])
        XCTAssertEqual(found.count, 1, "nested node_modules is part of the outer one")
    }

    func testHiddenToolFoldersAreNeverSearched() throws {
        try file(".vscode/extensions/ms-python/package.json", daysOld: 300)
        try file(".vscode/extensions/ms-python/node_modules/x", bytes: 9000)
        try file("site/package.json", daysOld: 300)
        try file("site/.next/cache/x")
        XCTAssertEqual(Scanner().scan([root]).map { ($0.path as NSString).lastPathComponent }, [".next"])
    }

    func testVirtualenvIsFoundByItsConfigFile() throws {
        try file("ml/requirements.txt")
        try file("ml/env-3.12/pyvenv.cfg")
        try file("ml/env-3.12/lib/site.py", bytes: 3000)
        try file("ml/src/__pycache__/a.pyc")
        let found = Scanner().scan([root])
        XCTAssertEqual(Set(found.map { ($0.path as NSString).lastPathComponent }), ["env-3.12", "__pycache__"])
    }

    func testOnlyFiltersEcosystems() throws {
        try file("a/package.json"); try file("a/node_modules/x")
        try file("b/Cargo.toml"); try file("b/target/x")
        XCTAssertEqual(Scanner(ecosystems: ["rust"]).scan([root]).map(\.ecosystem), ["rust"])
    }

    func testLastTouchedIgnoresBuildOutputAndGit() throws {
        try file("old/package.json", daysOld: 100)
        try file("old/src/index.js", daysOld: 60)
        try file("old/node_modules/fresh.js", daysOld: 0)   // reinstalling deps doesn't count as work
        try file("old/.git/FETCH_HEAD", daysOld: 0)         // nor does a background fetch
        let f = try XCTUnwrap(Scanner().scan([root]).first)
        XCTAssertEqual(Date().timeIntervalSince(f.lastTouched) / 86_400, 60, accuracy: 0.1)
    }

    func testStaleSelectionSortsBySize() throws {
        try file("big/package.json", daysOld: 90); try file("big/node_modules/x", bytes: 200_000)
        try file("small/package.json", daysOld: 90); try file("small/node_modules/x", bytes: 5000)
        try file("recent/package.json", daysOld: 1); try file("recent/node_modules/x", bytes: 900_000)
        let stale = Selection.stale(Scanner().scan([root]), olderThan: 30 * 86_400)
        XCTAssertEqual(stale.map { (($0.project as NSString).lastPathComponent) }, ["big", "small"])
        XCTAssertGreaterThanOrEqual(stale[0].bytes, 200_000)
    }

    func testHardLinksCountOnce() throws {
        try file("p/package.json")
        try file("p/node_modules/a", bytes: 100_000)
        XCTAssertEqual(link(root + "/p/node_modules/a", root + "/p/node_modules/b"), 0)
        let size = Scanner.diskUsage(root + "/p/node_modules")
        XCTAssertLessThan(size, 150_000, "a hard-linked copy frees nothing, so it isn't counted twice")
    }

    func testSymlinksAreNotFollowed() throws {
        try file("big/blob", bytes: 500_000)
        try file("p/package.json")
        try FileManager.default.createDirectory(atPath: root + "/p/node_modules", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: root + "/p/node_modules/link", withDestinationPath: root + "/big")
        XCTAssertLessThan(Scanner.diskUsage(root + "/p/node_modules"), 100_000)
    }

    func testTrashMovesTheFolderAway() throws {
        #if os(Linux)
        setenv("XDG_DATA_HOME", root + "/xdg", 1)
        #endif
        try file("t/package.json"); try file("t/node_modules/x")
        let trashed = try Trash.move(root + "/t/node_modules")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root + "/t/node_modules"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashed))
        try? FileManager.default.removeItem(atPath: trashed)   // don't leave test folders in the user's Trash
        #if os(Linux)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root + "/xdg/Trash/files/node_modules"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root + "/xdg/Trash/info/node_modules.trashinfo"))
        #endif
    }

    func testFormatting() {
        XCTAssertEqual(Format.bytes(999), "999 B")
        XCTAssertEqual(Format.bytes(1_500), "1.5 KB")
        XCTAssertEqual(Format.bytes(2_340_000_000), "2.3 GB")
        XCTAssertEqual(Format.bytes(512_000_000), "512 MB")
        XCTAssertEqual(Format.age("30d"), 30 * 86_400)
        XCTAssertEqual(Format.age("2w"), 14 * 86_400)
        XCTAssertEqual(Format.age("6m"), 180 * 86_400)
        XCTAssertEqual(Format.age("45"), 45 * 86_400)
        XCTAssertNil(Format.age("soon"))
        XCTAssertNil(Format.age(""))
        XCTAssertEqual(Format.path("/home/ada/code/x", home: "/home/ada"), "~/code/x")
        XCTAssertEqual(Format.path("/home/adam/x", home: "/home/ada"), "/home/adam/x")
        XCTAssertEqual(Format.days(86_400 * 3.5), "3 days")
    }

    func testRuleMatching() {
        XCTAssertEqual(Rules.match(folder: "target", siblings: ["pom.xml"], hasInside: { _ in false })?.ecosystem, "java")
        XCTAssertEqual(Rules.match(folder: "build", siblings: ["build.gradle.kts"], hasInside: { _ in false })?.ecosystem, "gradle")
        XCTAssertNil(Rules.match(folder: "build", siblings: ["CMakeLists.txt"], hasInside: { _ in false }))
        XCTAssertNil(Rules.match(folder: "deps", siblings: [], hasInside: { _ in false }))
        XCTAssertEqual(Rules.match(folder: ".venv", siblings: [], hasInside: { $0 == "pyvenv.cfg" })?.ecosystem, "python")
    }
}
