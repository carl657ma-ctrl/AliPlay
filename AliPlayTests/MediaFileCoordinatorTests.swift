import Foundation
import XCTest
@testable import AliPlay

final class MediaFileCoordinatorTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("AliPlayCoord-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testMissingFileThrowsFileNotFound() async {
        let missing = tempDir.appendingPathComponent("does-not-exist.mp4")
        do {
            _ = try await MediaFileCoordinator.prepareForPlayback(url: missing) { _ in }
            XCTFail("Expected fileNotFound error")
        } catch let error as MediaLoadError {
            XCTAssertEqual(error, .fileNotFound)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testZeroByteFileThrowsEmptyFile() async throws {
        let zeroFile = tempDir.appendingPathComponent("empty.mp4")
        FileManager.default.createFile(atPath: zeroFile.path, contents: Data())

        do {
            _ = try await MediaFileCoordinator.prepareForPlayback(url: zeroFile) { _ in }
            XCTFail("Expected emptyFile error")
        } catch let error as MediaLoadError {
            XCTAssertEqual(error, .emptyFile)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testValidFileOpensInPlaceWithoutCopying() async throws {
        let sample = tempDir.appendingPathComponent("Demo Video.mp4")
        let payload = Data(repeating: 0xAB, count: 2048)
        try payload.write(to: sample)

        let prepared = try await MediaFileCoordinator.prepareForPlayback(url: sample) { _ in }
        defer { prepared.lease.release() }

        XCTAssertEqual(prepared.url.standardizedFileURL, sample.standardizedFileURL)
        XCTAssertEqual(prepared.displayTitle, "Demo Video")
        XCTAssertEqual(prepared.fileSizeBytes, 2048)
    }
}
