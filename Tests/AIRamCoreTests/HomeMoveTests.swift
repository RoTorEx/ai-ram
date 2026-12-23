import XCTest
@testable import AIRamCore

final class HomeMoveTests: XCTestCase {
    private var user: URL!
    private var old: URL { user.appending(path: ".ai-board") }
    private var new: URL { user.appending(path: ".ai-ram") }
    private var move: HomeMove { HomeMove(userHome: user) }

    override func setUpWithError() throws {
        user = FileManager.default.temporaryDirectory.appending(path: "airam-move-\(UUID().uuidString)").standardizedFileURL
        try FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: user) }

    private func store(_ home: URL) -> PipeStore { PipeStore(paths: AIRamPaths(home: home, boardDBOverride: home.appending(path: "board.db"))) }
    private func linkTarget(_ url: URL) -> String? { try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) }

    func testTheFolderMovesOnceWithItsFilesAndKeepsTheOldNameAsALink() throws {
        _ = try store(old).createProject(name: "orchard")
        let before = try FileIdentity.ofRegularFile(path: old.appending(path: "board.db").path)
        XCTAssertEqual(move.home.path, old.path, "until the move the old folder is used, and no empty board appears beside it")

        XCTAssertEqual(try move.move(), .moved)
        XCTAssertEqual(move.home.path, new.path)
        XCTAssertEqual(linkTarget(old), ".ai-ram")
        XCTAssertNil(linkTarget(new))
        XCTAssertEqual(try FileIdentity.ofRegularFile(path: new.appending(path: "board.db").path), before, "moved, not copied")
        XCTAssertEqual(try move.move(), .alreadyMoved)

        // A program from before the move still writes by the old path.
        _ = try store(old).createProject(name: "lantern")
        XCTAssertEqual(try store(new).projects().count, 2)
        XCTAssertEqual(move.current(old.path + "/board.db"), new.path + "/board.db")
        XCTAssertEqual(move.current("/tmp/other.db"), "/tmp/other.db")

        XCTAssertEqual(try move.moveBack(), .movedBack)
        XCTAssertEqual(move.home.path, old.path)
        XCTAssertNil(linkTarget(new))
        XCTAssertEqual(try store(old).projects().count, 2)
    }

    func testAnOpenConnectionKeepsWorkingThroughTheMove() throws {
        _ = try store(old).createProject(name: "orchard")
        let open = try store(old).connect()
        try open.execute("BEGIN IMMEDIATE")
        try open.run("UPDATE projects SET name = 'changed'")
        XCTAssertEqual(try move.move(), .moved)
        try open.execute("COMMIT")
        XCTAssertEqual(try store(new).projects().map(\.name), ["changed"])
    }

    func testAnInterruptedMoveIsFinishedAndTwoFoldersAreRefused() throws {
        XCTAssertEqual(try move.move(), .nothingToMove)
        _ = try store(old).createProject(name: "orchard")
        try FileManager.default.createSymbolicLink(atPath: new.path, withDestinationPath: ".ai-ram")
        XCTAssertEqual(move.home.path, old.path)
        XCTAssertEqual(try move.move(), .moved)
        XCTAssertEqual(try store(new).projects().count, 1)

        try FileManager.default.removeItem(at: old)
        XCTAssertEqual(try move.move(), .alreadyMoved)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        XCTAssertThrowsError(try move.move())
        XCTAssertThrowsError(try move.moveBack())
        XCTAssertEqual(try store(new).projects().count, 1)
    }

    func testSettingsUnderTheFormerNameStillPointAwayFromTheRealBoard() throws {
        XCTAssertEqual(AIRamPaths.setting("HOME", environment: ["AI_BOARD_HOME": "/tmp/a"]), "/tmp/a")
        XCTAssertEqual(AIRamPaths.setting("HOME", environment: ["AI_BOARD_HOME": "/tmp/a", "AI_RAM_HOME": "/tmp/b"]), "/tmp/b")
        XCTAssertEqual(AIRamPaths.boardDBSetting(environment: ["AI_BOARD_TASKS_DB": "/tmp/c"]), "/tmp/c")
        XCTAssertNil(AIRamPaths.boardDBSetting(environment: ["AI_RAM_DB": " "]))
    }
}
