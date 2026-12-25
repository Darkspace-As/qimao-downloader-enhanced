import Foundation
import XCTest
import BookCore

final class MaoFanImportTests: XCTestCase {
    func testImportEditAndRead() throws {
        let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["MAOFAN_SAMPLES"])
        let fm = FileManager.default
        let samples = try fm.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "epub" }
        XCTAssertGreaterThanOrEqual(samples.count, 12)
        XCTAssertTrue(samples.contains { $0.lastPathComponent == "sample-resume-121.epub" })
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let store = ProjectStore(root: root)
        for file in samples {
            let original = try IndexedPublication.open(file, verifyAll: true)
            XCTAssertFalse(original.resourcePaths.isEmpty)
            print("Verifying", file.lastPathComponent)
            let draft = try store.importFile(file)
            let title = "校订 · " + draft.title
            let saved = try store.commitEdits(draft, operations: [
                .metadata(title: title, author: draft.author)
            ])
            let reopened = try store.read(saved.id)
            XCTAssertEqual(reopened.title, title)
            let prepared = try store.prepareEPUB(reopened)
            XCTAssertFalse(prepared.publication.resourcePaths.isEmpty)
            XCTAssertEqual(prepared.publication.title, title)
            XCTAssertEqual(prepared.publication.documentCount, original.documentCount)
            for path in original.resourcePaths where path.hasPrefix("EPUB/images/") {
                let before = try XCTUnwrap(original.resourceData(at: path))
                XCTAssertEqual(try prepared.publication.resourceData(at: path), before, path)
            }
            XCTAssertTrue(prepared.report.missing.isEmpty, file.lastPathComponent)
            print("BookCraft verified import, edit, reload and export", file.lastPathComponent)
        }
    }
}
