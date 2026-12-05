import Foundation
import CoreGraphics

struct ScanRecord: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    let created: Date
    let pages: Int
    let text: String

    func contains(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query) || text.localizedStandardContains(query)
    }

    func excerpt(for query: String) -> String? {
        guard !query.isEmpty, let range = text.localizedStandardRange(of: query) else { return nil }
        let line = text[text.lineRange(for: range)].trimmingCharacters(in: .whitespacesAndNewlines)
        return line
    }
}

enum LibraryError: LocalizedError {
    case invalidName, unsupportedImage, noPages, cannotWrite
    var errorDescription: String? {
        switch self {
        case .invalidName: return "Enter a name for this document."
        case .unsupportedImage: return "One of these images could not be opened. Try a JPEG, PNG, or HEIC image saved on this device."
        case .noPages: return "This scan has no pages."
        case .cannotWrite: return "The PDF could not be saved. Check the available storage and try again."
        }
    }
}

/// A document becomes visible only once its PDF and searchable metadata are both ready.
struct ScanLibrary {
    let root: URL
    private let fm = FileManager.default

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Paperkeep", isDirectory: true)
    }

    private func prepare() throws {
        var folder = root
        try fm.createDirectory(at: folder, withIntermediateDirectories: true,
                               attributes: [.protectionKey: FileProtectionType.complete])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
    }

    func records() throws -> [ScanRecord] {
        try prepare()
        let folders = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                  options: .skipsHiddenFiles)
        return try folders.compactMap { folder in
            guard let id = UUID(uuidString: folder.lastPathComponent) else { return nil }
            let data = try Data(contentsOf: metadataURL(id))
            return try JSONDecoder().decode(ScanRecord.self, from: data)
        }.sorted { $0.created > $1.created }
    }

    func pdf(_ id: UUID) -> URL { directory(id).appendingPathComponent("document.pdf") }
    private func directory(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func metadataURL(_ id: UUID) -> URL { directory(id).appendingPathComponent("record.json") }

    func create(from input: PageInput, progress: (Int, Int) -> Void) throws -> ScanRecord {
        try prepare()
        let id = UUID()
        let work = root.appendingPathComponent(".\(id.uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: false,
                               attributes: [.protectionKey: FileProtectionType.complete])
        defer { try? fm.removeItem(at: work) }
        let url = work.appendingPathComponent("document.pdf")
        let result = try ScanPDF.write(input: input, to: url, progress: progress)
        guard CGPDFDocument(url as CFURL)?.numberOfPages == input.count else { throw LibraryError.cannotWrite }
        try fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        let now = Date()
        let record = ScanRecord(id: id, title: "Scan · " + now.formatted(date: .abbreviated, time: .shortened),
                                created: now, pages: input.count, text: result)
        try write(record, to: work.appendingPathComponent("record.json"))
        try fm.moveItem(at: work, to: directory(id))
        return record
    }

    func rename(_ record: ScanRecord, to title: String) throws -> ScanRecord {
        var updated = record
        updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !updated.title.isEmpty else { throw LibraryError.invalidName }
        try write(updated, to: metadataURL(record.id))
        return updated
    }

    private func write(_ record: ScanRecord, to url: URL) throws {
        try JSONEncoder().encode(record).write(to: url, options: [.atomic, .completeFileProtection])
    }

    func remove(_ record: ScanRecord) throws { try fm.removeItem(at: directory(record.id)) }
}
