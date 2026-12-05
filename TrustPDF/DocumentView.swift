import SwiftUI
import PDFKit
import UniformTypeIdentifiers

private struct ExportPDF: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let data: Data
    init(url: URL) throws { data = try Data(contentsOf: url, options: .mappedIfSafe) }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor
private final class Reader: ObservableObject {
    let view = PDFView()
    let document: PDFDocument?
    @Published var matches: [PDFSelection] = []
    @Published var index = 0
    @Published var page = 1
    private var pageChanges: NSObjectProtocol?

    init(url: URL) {
        document = PDFDocument(url: url)
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        view.backgroundColor = .secondarySystemBackground
        view.document = document
        view.autoScales = true
        pageChanges = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view,
                                                               queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let current = self.view.currentPage, let document = self.document else { return }
                self.page = document.index(for: current) + 1
            }
        }
    }

    deinit { if let pageChanges { NotificationCenter.default.removeObserver(pageChanges) } }

    func find(_ value: String) {
        let term = value.trimmingCharacters(in: .whitespacesAndNewlines)
        matches = term.isEmpty ? [] : document?.findString(term, withOptions: [.caseInsensitive, .diacriticInsensitive]) ?? []
        index = 0
        if matches.isEmpty {
            view.clearSelection()
            view.highlightedSelections = []
        } else { showMatch(0) }
    }

    func showMatch(_ offset: Int) {
        guard !matches.isEmpty else { return }
        index = (index + offset + matches.count) % matches.count
        let selection = matches[index]
        selection.color = UIColor(red: 1, green: 0.62, blue: 0.96, alpha: 0.72)
        view.highlightedSelections = [selection]
        view.go(to: selection)
    }
}

private struct PDFCanvas: UIViewRepresentable {
    let reader: Reader
    func makeUIView(context: Context) -> PDFView { reader.view }
    func updateUIView(_ view: PDFView, context: Context) {}
}

struct DocumentView: View {
    let record: ScanRecord
    let url: URL
    let onRename: (String) throws -> Void
    let onDelete: () throws -> Void

    @StateObject private var reader: Reader
    @State private var finding: Bool
    @State private var search: String
    @State private var renaming = false
    @State private var name = ""
    @State private var deleting = false
    @State private var exporting = false
    @State private var export: ExportPDF?
    @State private var errorMessage = ""
    @State private var hasError = false
    @FocusState private var searchFocus: Bool

    init(record: ScanRecord, url: URL, initialQuery: String, onRename: @escaping (String) throws -> Void,
         onDelete: @escaping () throws -> Void) {
        self.record = record
        self.url = url
        self.onRename = onRename
        self.onDelete = onDelete
        _reader = StateObject(wrappedValue: Reader(url: url))
        _finding = State(initialValue: !initialQuery.isEmpty)
        _search = State(initialValue: initialQuery)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(record.title).font(.title2.weight(.semibold)).lineLimit(3)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    Image(systemName: record.text.isEmpty ? "doc" : "text.magnifyingglass")
                    Text(record.text.isEmpty ? "No readable text detected" : "Searchable PDF")
                    Spacer()
                    Text("Page \(reader.page) of \(record.pages)").monospacedDigit()
                }.font(.caption).foregroundStyle(Palette.secondary)
            }.padding(.horizontal, 18).padding(.vertical, 13)
            if finding { searchBar }
            Divider()
            if reader.document != nil {
                PDFCanvas(reader: reader)
            } else {
                ContentUnavailableView("Couldn’t open PDF", systemImage: "doc.badge.ellipsis",
                                       description: Text("Return to the library and try opening it again."))
            }
        }
        .background(Palette.paper)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    finding.toggle()
                    if finding { searchFocus = true } else { search = ""; reader.find("") }
                } label: { Image(systemName: "magnifyingglass") }
                    .accessibilityLabel("Find text in PDF")
                Menu {
                    Button("Rename", systemImage: "pencil") { name = record.title; renaming = true }
                    Button("Export PDF", systemImage: "square.and.arrow.up") {
                        do { export = try ExportPDF(url: url); exporting = true } catch { report(error) }
                    }
                    Divider()
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Document actions")
            }
        }
        .task(id: search) {
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            reader.find(search)
        }
        .fileExporter(isPresented: $exporting, document: export, contentType: .pdf,
                      defaultFilename: record.title.replacingOccurrences(of: "/", with: "-")) { result in
            export = nil
            if case .failure(let error) = result, (error as NSError).code != NSUserCancelledError { report(error) }
        }
        .alert("Rename document", isPresented: $renaming) {
            TextField("Document name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { do { try onRename(name) } catch { report(error) } }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("Delete this document?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete document", role: .destructive) { do { try onDelete() } catch { report(error) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This removes the PDF and its searchable text from your library.") }
        .alert("Document error", isPresented: $hasError) { Button("OK") {} } message: { Text(errorMessage) }
    }

    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondary)
            TextField("Find in PDF", text: $search).focused($searchFocus)
                .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                .onSubmit { reader.showMatch(0) }
            if !search.isEmpty {
                Text(reader.matches.isEmpty ? "0 found" : "\(reader.index + 1)/\(reader.matches.count)")
                    .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
                Button { reader.showMatch(-1) } label: { Image(systemName: "chevron.up").frame(minWidth: 28, minHeight: 44) }
                    .disabled(reader.matches.isEmpty).accessibilityLabel("Previous match")
                Button { reader.showMatch(1) } label: { Image(systemName: "chevron.down").frame(minWidth: 28, minHeight: 44) }
                    .disabled(reader.matches.isEmpty).accessibilityLabel("Next match")
            }
        }.font(.subheadline).padding(.horizontal, 12).frame(minHeight: 44)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.rule) }
            .padding(.horizontal, 16).padding(.bottom, 12)
    }

    private func report(_ error: Error) { errorMessage = error.localizedDescription; hasError = true }
}
