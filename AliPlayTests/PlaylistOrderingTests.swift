import XCTest
@testable import AliPlay

final class PlaylistOrderingTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AliPlay-PlaylistTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    func testFolderPlaylistBuilderFiltersNonVideosAndSortsNaturally() throws {
        let names = [
            "Episode 10.mkv",
            "Episode 2.mkv",
            "Episode 1.mp4",
            "notes.txt",
            ".hidden.mp4",
            "subtitle.srt",
        ]
        for name in names {
            let fileURL = tempDir.appendingPathComponent(name)
            try Data([0x01, 0x02]).write(to: fileURL)
        }
        let nestedDir = tempDir.appendingPathComponent("Subfolder", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)

        let playlist = try FolderPlaylistBuilder.buildFromFolder(url: tempDir)
        defer { playlist.releaseLeases() }

        XCTAssertEqual(
            playlist.items.map(\.lastPathComponent),
            ["Episode 1.mp4", "Episode 2.mkv", "Episode 10.mkv"]
        )
    }

    func testEmptyFolderThrowsNoSupportedVideos() throws {
        try Data("hello".utf8).write(to: tempDir.appendingPathComponent("readme.txt"))

        XCTAssertThrowsError(try FolderPlaylistBuilder.buildFromFolder(url: tempDir)) { error in
            XCTAssertEqual(error as? FolderPlaylistError, .noSupportedVideos)
        }
    }

    func testMultiFileSelectionSortsNaturally() throws {
        let urls = [
            tempDir.appendingPathComponent("Clip 12.mov"),
            tempDir.appendingPathComponent("Clip 3.mov"),
            tempDir.appendingPathComponent("Clip 1.webm"),
        ]
        for url in urls {
            try Data([0x00]).write(to: url)
        }

        let built = try FolderPlaylistBuilder.buildFromSelection(urls: urls)
        defer { built.releaseLeases() }

        XCTAssertEqual(
            built.items.map(\.lastPathComponent),
            ["Clip 1.webm", "Clip 3.mov", "Clip 12.mov"]
        )
    }

    func testRecentsFilterSearchAndSort() {
        let now = Date()
        let records = [
            PlaybackRecord(
                id: "1",
                displayTitle: "Episode 10",
                fileName: "Episode 10.mkv",
                fileExtension: "mkv",
                standardizedPath: "/tmp/e10.mkv",
                fileSizeBytes: 100,
                lastPlayedAt: now.addingTimeInterval(-60)
            ),
            PlaybackRecord(
                id: "2",
                displayTitle: "Episode 2",
                fileName: "Episode 2.mp4",
                fileExtension: "mp4",
                standardizedPath: "/tmp/e2.mp4",
                fileSizeBytes: 100,
                lastPlayedAt: now
            ),
            PlaybackRecord(
                id: "3",
                displayTitle: "Desert Documentary",
                fileName: "Desert Documentary.avi",
                fileExtension: "avi",
                standardizedPath: "/tmp/doc.avi",
                fileSizeBytes: 100,
                lastPlayedAt: now.addingTimeInterval(-120)
            ),
        ]

        let byRecent = RecentsFilter.apply(records: records, query: "", sortOrder: .recent)
        XCTAssertEqual(byRecent.map(\.id), ["2", "1", "3"])

        let byName = RecentsFilter.apply(records: records, query: "", sortOrder: .name)
        XCTAssertEqual(byName.map(\.displayTitle), ["Desert Documentary", "Episode 2", "Episode 10"])

        let searched = RecentsFilter.apply(records: records, query: "mkv", sortOrder: .recent)
        XCTAssertEqual(searched.map(\.id), ["1"])
    }
}
