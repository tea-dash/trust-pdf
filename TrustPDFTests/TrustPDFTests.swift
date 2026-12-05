import XCTest
import PDFKit
import UIKit
@testable import TrustPDF

final class TrustPDFTests: XCTestCase {
    private var folder: URL!
    private var library: ScanLibrary!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        library = ScanLibrary(root: folder)
    }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    func testOCRInsideSavedPDFAndLibraryAcrossRelaunch() throws {
        let pageSize = CGSize(width: 1000, height: 1400)
        let words = ["Dahlia invoice 4815", "Orchid receipt 9127"]
        let images = words.map { phrase in
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: pageSize, format: format).image { _ in
                UIColor.white.setFill()
                UIRectFill(CGRect(origin: .zero, size: pageSize))
                (phrase as NSString).draw(at: CGPoint(x: 85, y: 190),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 56), .foregroundColor: UIColor.black])
            }.cgImage!
        }
        var progress: [Int] = []
        let record = try library.create(from: PageInput(count: 2) { images[$0] }) { current, _ in progress.append(current) }
        XCTAssertEqual(progress, [1, 2])
        XCTAssertEqual(record.pages, 2)
        let updated = try library.rename(record, to: "Garden paperwork")
        let reopened = ScanLibrary(root: folder)
        let saved = try XCTUnwrap(reopened.records().first)
        XCTAssertEqual(saved.title, "Garden paperwork")
        XCTAssertTrue(saved.contains("ORCHID"))
        XCTAssertTrue(saved.contains("garden"))
        XCTAssertFalse(saved.contains("missing phrase"))
        XCTAssertTrue(try XCTUnwrap(saved.excerpt(for: "orchid")).contains("9127"))

        // Reopen only the exported PDF bytes, independently of Trust PDF's index.
        let pdf = try XCTUnwrap(PDFDocument(data: Data(contentsOf: reopened.pdf(updated.id))))
        XCTAssertEqual(pdf.pageCount, 2)
        for (i, term) in ["dahlia", "orchid"].enumerated() {
            let matches = pdf.findString(term, withOptions: .caseInsensitive)
            XCTAssertEqual(matches.count, 1)
            let match = try XCTUnwrap(matches.first)
            let page = try XCTUnwrap(match.pages.first)
            XCTAssertEqual(pdf.index(for: page), i)
            let bounds = match.bounds(for: page)
            XCTAssertTrue(bounds.width > 20)
            let pageHeight = page.bounds(for: .mediaBox).height
            XCTAssertTrue((0.78...0.89).contains(bounds.midY / pageHeight), "Text selection should overlap the printed line.")
        }
        XCTAssertEqual(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        XCTAssertThrowsError(try reopened.rename(saved, to: "  "))
        try reopened.remove(saved)
        XCTAssertTrue(try reopened.records().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reopened.pdf(saved.id).path))
    }

    func testFailedImageImportLeavesNoPartialDocument() throws {
        let missing = folder.appendingPathComponent("missing.jpg")
        XCTAssertThrowsError(try library.create(from: PageInput(files: [missing])) { _, _ in })
        XCTAssertTrue(try library.records().isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}
