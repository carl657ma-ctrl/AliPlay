import XCTest
@testable import AliPlay

final class ThumbnailCacheTests: XCTestCase {
    private var cacheDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        cacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AliPlay-ThumbCacheTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let cacheDir {
            try? FileManager.default.removeItem(at: cacheDir)
        }
        try super.tearDownWithError()
    }

    func testStoreLoadAndRemoveThumbnail() async {
        let cache = ThumbnailCache(directory: cacheDir, maxDiskBytes: 1024 * 1024)
        let samplePayload = Data(repeating: 0xAB, count: 4096)

        await cache.store(imageData: samplePayload, for: "video-1")
        let fetched = await cache.cachedData(for: "video-1")
        XCTAssertEqual(fetched, samplePayload)

        let usage = await cache.currentDiskUsageBytes()
        XCTAssertGreaterThanOrEqual(usage, samplePayload.count)

        await cache.removeThumbnail(for: "video-1")
        let afterRemove = await cache.cachedData(for: "video-1")
        XCTAssertNil(afterRemove)
    }

    func testDiskCapEvictsOldestEntriesAndClearAllEmptiesDirectory() async throws {
        // Minimum enforced cap is 16 KB
        let cache = ThumbnailCache(directory: cacheDir, maxDiskBytes: 20 * 1024)
        let chunk = Data(repeating: 0xCD, count: 9 * 1024)

        await cache.store(imageData: chunk, for: "oldest")
        try await Task.sleep(for: .milliseconds(40))
        await cache.store(imageData: chunk, for: "middle")
        try await Task.sleep(for: .milliseconds(40))
        await cache.store(imageData: chunk, for: "newest")

        let usage = await cache.currentDiskUsageBytes()
        XCTAssertLessThanOrEqual(usage, 20 * 1024)

        let newest = await cache.cachedData(for: "newest")
        XCTAssertNotNil(newest)

        await cache.clearAll()
        let usageAfterClear = await cache.currentDiskUsageBytes()
        XCTAssertEqual(usageAfterClear, 0)
    }
}
