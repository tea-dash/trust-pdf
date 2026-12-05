import UIKit
import Vision
import VisionKit
import CoreText
import ImageIO

/// Supplies a page at a time so a long scan doesn't retain every full-resolution image.
struct PageInput {
    let count: Int
    let load: (Int) throws -> CGImage

    init(count: Int, load: @escaping (Int) throws -> CGImage) {
        self.count = count
        self.load = load
    }

    init(files: [URL]) {
        self.init(count: files.count) { index in
            let url = files[index]
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let coordinator = NSFileCoordinator()
            var coordinationError: NSError?
            var decoded: CGImage?
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { local in
                guard let source = CGImageSourceCreateWithURL(local as CFURL, nil) else { return }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 3200,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }
            if let coordinationError { throw coordinationError }
            guard let decoded else { throw LibraryError.unsupportedImage }
            return decoded
        }
    }

    init(scan: VNDocumentCameraScan) {
        self.init(count: scan.pageCount) { index in
            let image = scan.imageOfPage(at: index)
            let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
            let scale = min(1, 3200 / max(1, max(pixels.width, pixels.height)))
            let size = CGSize(width: max(1, (pixels.width * scale).rounded()),
                              height: max(1, (pixels.height * scale).rounded()))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                UIColor.white.setFill()
                UIRectFill(CGRect(origin: .zero, size: size))
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            guard let cgImage = upright.cgImage else { throw LibraryError.unsupportedImage }
            return cgImage
        }
    }
}

enum ScanPDF {
    static func write(input: PageInput, to url: URL, progress: (Int, Int) -> Void) throws -> String {
        guard input.count > 0 else { throw LibraryError.noPages }
        guard let pdf = CGContext(url as CFURL, mediaBox: nil, nil) else { throw LibraryError.cannotWrite }
        defer { pdf.closePDF() }
        var pageText: [String] = []
        for index in 0..<input.count {
            try Task.checkCancellation()
            progress(index + 1, input.count)
            let text = try autoreleasepool {
                let image = try input.load(index)
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.automaticallyDetectsLanguage = true
                request.usesLanguageCorrection = true
                try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
                let observations = request.results ?? []
                let scale = 842 / CGFloat(max(image.width, image.height))
                var page = CGRect(x: 0, y: 0, width: CGFloat(image.width) * scale,
                                  height: CGFloat(image.height) * scale)
                let box = Data(bytes: &page, count: MemoryLayout<CGRect>.size)
                pdf.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
                pdf.setFillColor(UIColor.white.cgColor)
                pdf.fill(page)
                pdf.draw(image, in: page)
                var lines: [String] = []
                for observation in observations {
                    guard let candidate = observation.topCandidates(1).first else { continue }
                    let rect = VNImageRectForNormalizedRect(observation.boundingBox, image.width, image.height)
                        .applying(CGAffineTransform(scaleX: scale, y: scale))
                    drawText(candidate.string, in: rect, context: pdf)
                    lines.append(candidate.string)
                }
                pdf.endPDFPage()
                return lines.joined(separator: "\n")
            }
            pageText.append(text)
        }
        return pageText.joined(separator: "\n\n")
    }

    /// Core Text preserves Unicode mappings for PDFKit search and selection.
    private static func drawText(_ text: String, in box: CGRect, context: CGContext) {
        let string = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 12)])
        let line = CTLineCreateWithAttributedString(string)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        guard width > 0, ascent + descent > 0 else { return }
        context.saveGState()
        context.translateBy(x: box.minX, y: box.minY)
        context.scaleBy(x: box.width / width, y: box.height / (ascent + descent))
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: 0, y: descent)
        context.setTextDrawingMode(.invisible)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
