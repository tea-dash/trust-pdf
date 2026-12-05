import SwiftUI
import PDFKit
import AVFoundation
import VisionKit
import UniformTypeIdentifiers

private enum SortOrder: String, CaseIterable {
    case newest = "Newest first", oldest = "Oldest first", name = "Name"

    func sorted(_ records: [ScanRecord]) -> [ScanRecord] {
        records.sorted { lhs, rhs in
            switch self {
            case .newest: lhs.created > rhs.created
            case .oldest: lhs.created < rhs.created
            case .name: lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        }
    }
}

private enum LibraryRoute: Hashable {
    case search
    case document(UUID, String)
}

private enum Notice: Identifiable {
    case message(String), cameraUnavailable, cameraDenied
    var id: String {
        switch self {
        case .message(let value): value
        case .cameraUnavailable: "cameraUnavailable"
        case .cameraDenied: "cameraDenied"
        }
    }
}

struct LibraryView: View {
    private let library = ScanLibrary()
    @State private var documents: [ScanRecord] = []
    @State private var path: [LibraryRoute] = []
    @AppStorage("showLibraryShortcuts") private var showShortcuts = true
    @AppStorage("librarySortOrder") private var order = SortOrder.newest
    @State private var importing = false
    @State private var camera = false
    @State private var privacy = false
    @State private var working = false
    @State private var progress = ""
    @State private var notice: Notice?
    @State private var loadFailed = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack(path: $path) {
            libraryContent
                .navigationTitle("Documents")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { privacy = true } label: {
                            Image(systemName: "lock.shield").foregroundStyle(Palette.accentInk)
                        }.accessibilityLabel("On-device privacy")
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button { path.append(.search) } label: { Image(systemName: "magnifyingglass") }
                            .accessibilityLabel("Search documents")
                        Menu {
                            sortPicker($order)
                            Divider()
                            Button(showShortcuts ? "Hide shortcuts" : "Show shortcuts",
                                   systemImage: showShortcuts ? "eye.slash" : "eye") { showShortcuts.toggle() }
                        } label: { Image(systemName: "ellipsis") }
                            .accessibilityLabel("Library options")
                    }
                }
                .navigationDestination(for: LibraryRoute.self) { route in
                    switch route {
                    case .search:
                        LibrarySearch(documents: documents, library: library, order: $order) { record, term in
                            path.append(.document(record.id, term))
                        }
                    case .document(let id, let term):
                        if let document = documents.first(where: { $0.id == id }) {
                            DocumentView(record: document, url: library.pdf(id), initialQuery: term, onRename: { title in
                                let updated = try library.rename(document, to: title)
                                documents = documents.map { $0.id == id ? updated : $0 }
                            }, onDelete: {
                                try library.remove(document)
                                path.removeLast()
                                documents.removeAll { $0.id == id }
                            })
                        }
                    }
                }
        }
        .foregroundStyle(Palette.primary)
        .task { reload() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in reload() }
        .overlay { if working { progressOverlay } }
        .fullScreenCover(isPresented: $camera) {
            DocumentCamera(onScan: { scan in
                camera = false
                process(PageInput(scan: scan))
            }, onCancel: { camera = false }, onFailure: { error in
                camera = false
                notice = .message(error.localizedDescription)
            }).ignoresSafeArea()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let files):
                if !files.isEmpty { process(PageInput(files: files)) }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { notice = .message(error.localizedDescription) }
            }
        }
        .sheet(isPresented: $privacy) { PrivacySheet() }
        .alert(item: $notice) { problem in
            switch problem {
            case .cameraUnavailable:
                Alert(title: Text("Camera scanner unavailable"), message: Text("You can still make a searchable PDF from images in Files."),
                      primaryButton: .default(Text("Import images")) { importing = true }, secondaryButton: .cancel())
            case .cameraDenied:
                Alert(title: Text("Allow camera access"), message: Text("Enable Camera for Trust PDF in Settings to scan a page."),
                      primaryButton: .default(Text("Open Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }, secondaryButton: .cancel())
            case .message(let message):
                Alert(title: Text("Trust PDF"), message: Text(message), dismissButton: .default(Text("OK")))
            }
        }
    }

    private var libraryContent: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    if showShortcuts {
                        LibraryShortcuts(width: geometry.size.width, scan: startCamera, search: { path.append(.search) },
                                         hide: { showShortcuts = false })
                            .padding(.top, 16).padding(.bottom, 10)
                    }
                    if loadFailed {
                        ContentUnavailableView {
                            Label("Couldn’t open library", systemImage: "folder.badge.questionmark")
                        } actions: { Button("Try again", action: reload) }
                    } else if documents.isEmpty {
                        VStack(spacing: 8) {
                            FolderDrawing().frame(width: 74, height: 55).padding(.bottom, 4)
                            Text("No documents yet").font(.headline)
                            Text("Tap + to scan or import a page.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: showShortcuts ? 210 : geometry.size.height * 0.65)
                    } else {
                        DocumentRows(records: order.sorted(documents), library: library, term: "") { record in
                            path.append(.document(record.id, ""))
                        }
                    }
                }.padding(.bottom, 88)
            }
            .overlay(alignment: .bottomLeading) { addButton.padding(.leading, 16).padding(.bottom, 14) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { libraryFooter }
        .background(Color(uiColor: .systemBackground))
    }

    private var addButton: some View {
        Menu {
            Button("Scan document", systemImage: "doc.viewfinder", action: startCamera)
            Button("Import images", systemImage: "photo.on.rectangle.angled") { importing = true }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 30, weight: .regular)).foregroundStyle(Palette.ink)
                .frame(width: 60, height: 60)
                .background(Palette.pink.gradient, in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(0.65), lineWidth: 1.5).padding(1) }
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
        .buttonStyle(.plain).accessibilityLabel("Add document")
    }

    private var libraryFooter: some View {
        HStack(spacing: 12) {
            BrandMark().frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Trust PDF").font(.subheadline.weight(.semibold))
                let location = UIDevice.current.userInterfaceIdiom == .pad ? "On this iPad" : "On this iPhone"
                Text("\(documents.count) \(documents.count == 1 ? "document" : "documents") · \(location)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground).overlay(Palette.pink.opacity(0.08)))
        .overlay(alignment: .top) { Divider() }
    }

    private var progressOverlay: some View {
        ZStack {
            Color.black.opacity(0.22).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().tint(Palette.accentInk)
                Text("Creating searchable PDF").font(.headline)
                Text(progress).font(.subheadline).foregroundStyle(Palette.secondary)
            }.padding(26).background(Palette.surface, in: RoundedRectangle(cornerRadius: 20))
        }.accessibilityAddTraits(.isModal)
    }

    private func reload() {
        do { documents = try library.records(); loadFailed = false }
        catch { loadFailed = true; notice = .message(error.localizedDescription) }
    }

    private func startCamera() {
        guard VNDocumentCameraViewController.isSupported, AVCaptureDevice.default(for: .video) != nil else {
            notice = .cameraUnavailable
            return
        }
        Task { @MainActor in
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            if granted { camera = true } else { notice = .cameraDenied }
        }
    }

    private func process(_ input: PageInput) {
        guard !working else { return }
        working = true
        progress = "Preparing pages…"
        Task { @MainActor in
            defer { working = false }
            do {
                let record = try await Task.detached(priority: .userInitiated) { [library] in
                    try library.create(from: input) { current, total in
                        DispatchQueue.main.async { progress = "Reading page \(current) of \(total)…" }
                    }
                }.value
                documents.insert(record, at: 0)
                path.append(.document(record.id, ""))
            } catch { notice = .message(error.localizedDescription) }
        }
    }
}

private func sortPicker(_ order: Binding<SortOrder>) -> some View {
    Picker("Sort by", selection: order) {
        ForEach(SortOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
    }
}

private struct LibraryShortcuts: View {
    let width: CGFloat
    let scan: () -> Void
    let search: () -> Void
    let hide: () -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                card("Turn paper into a searchable PDF.", button: "Scan a document",
                     color: Palette.scanCard, action: scan) { ScannerDrawing() }
                card("Find a word inside any scan.", button: "Search your library",
                     color: Palette.searchCard, action: search) { SearchDrawing() }
            }.scrollTargetLayout()
        }
        .contentMargins(.horizontal, 18, for: .scrollContent)
        .scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned)
    }

    private func card<Art: View>(_ text: String, button: String, color: Color,
                                 action: @escaping () -> Void, @ViewBuilder art: () -> Art) -> some View {
        VStack(spacing: 0) {
            art().frame(width: 98, height: 78).padding(.top, 23)
            Text(text).font(.subheadline).multilineTextAlignment(.center)
                .foregroundStyle(Palette.primary).padding(.horizontal, 12).padding(.top, 10)
            Spacer(minLength: 15)
            Button(action: action) {
                Text(button).font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(Palette.shortcutButton, in: Capsule())
            }.buttonStyle(.plain).foregroundStyle(Palette.accentInk)
                .padding(.horizontal, 16).padding(.bottom, 15)
        }
        .frame(width: min(width * 0.79, 370)).frame(minHeight: 198)
        .background(color, in: RoundedRectangle(cornerRadius: 26))
        .overlay(alignment: .topTrailing) {
            Button(action: hide) {
                Image(systemName: "xmark").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.accentInk).frame(width: 44, height: 44)
            }.buttonStyle(.plain).accessibilityLabel("Hide shortcuts").padding(3)
        }
    }
}

private struct DocumentRows: View {
    let records: [ScanRecord]
    let library: ScanLibrary
    let term: String
    let open: (ScanRecord) -> Void

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(records) { record in
                Button { open(record) } label: {
                    DocumentRow(record: record, url: library.pdf(record.id), excerpt: record.excerpt(for: term))
                }.buttonStyle(.plain)
                Divider().padding(.leading, 64)
            }
        }
    }
}

private struct DocumentRow: View {
    let record: ScanRecord
    let url: URL
    let excerpt: String?
    @State private var image: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(.gray.opacity(0.45), lineWidth: 0.6) }
                } else {
                    Image(systemName: "doc").foregroundStyle(.secondary)
                }
            }.frame(width: 40, height: 41).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title).font(.body.weight(.medium)).lineLimit(2)
                Text("\(record.created.formatted(date: .numeric, time: .shortened)) – \(record.pages) \(record.pages == 1 ? "page" : "pages")")
                    .font(.caption).foregroundStyle(.secondary)
                if let excerpt {
                    Text(excerpt).font(.caption).foregroundStyle(Palette.accentInk).lineLimit(2)
                }
            }
            Spacer(minLength: 4)
        }
        .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
        .task(id: url) {
            image = await Task.detached(priority: .utility) {
                PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: 120, height: 123), for: .mediaBox)
            }.value
        }
    }
}

private enum SearchScope: String, CaseIterable {
    case all = "Names and page text", names = "Document names", text = "Page text"
    func includes(_ record: ScanRecord, term: String) -> Bool {
        switch self {
        case .all: record.contains(term)
        case .names: record.title.localizedStandardContains(term)
        case .text: record.text.localizedStandardContains(term)
        }
    }
}

private struct LibrarySearch: View {
    let documents: [ScanRecord]
    let library: ScanLibrary
    @Binding var order: SortOrder
    let open: (ScanRecord, String) -> Void
    @State private var query = ""
    @State private var scope = SearchScope.all
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let matches = term.isEmpty ? [] : order.sorted(documents.filter { scope.includes($0, term: term) })
        ZStack {
            if term.isEmpty || matches.isEmpty {
                VStack(spacing: 16) {
                    SearchDrawing().frame(maxWidth: 142, maxHeight: 138)
                    Text(term.isEmpty ? "Search document names\nand text inside your scans." : "No matching documents")
                        .font(.body).multilineTextAlignment(.center)
                }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    DocumentRows(records: matches, library: library, term: scope == .names ? "" : term) { record in
                        focused = false
                        let find = scope != .names && record.excerpt(for: term) != nil
                        open(record, find ? term : "")
                    }
                }.scrollDismissesKeyboard(.interactively)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { entryBar }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu { sortPicker($order) } label: { Image(systemName: "line.3.horizontal.decrease") }
                    .accessibilityLabel("Sort search results")
                Menu {
                    Picker("Search in", selection: $scope) {
                        ForEach(SearchScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Image(systemName: "checklist").foregroundStyle(scope == .all ? Palette.primary : Palette.accentInk)
                }.accessibilityLabel("Search scope")
            }
        }
        .task { if query.isEmpty { focused = true } }
    }

    private var entryBar: some View {
        HStack(spacing: 9) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                TextField("Search", text: $query)
                    .accessibilityLabel("Search names or document text")
                    .focused($focused).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().submitLabel(.search)
                if !query.isEmpty {
                    Button { query = ""; focused = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.accessibilityLabel("Clear search")
                }
            }.padding(.horizontal, 14).frame(minHeight: 48).searchSurface()
            Button { focused = false; dismiss() } label: {
                Image(systemName: "xmark").font(.title3).frame(width: 48, height: 48).searchSurface()
            }.accessibilityLabel("Close search")
        }
        .buttonStyle(.plain).padding(.horizontal, 9).padding(.vertical, 7)
    }
}

private extension View {
    @ViewBuilder func searchSurface() -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: .capsule)
        } else {
            self.background(.regularMaterial, in: Capsule())
                .overlay { Capsule().strokeBorder(Palette.rule) }
        }
    }
}

private struct PrivacySheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "lock.shield").font(.system(size: 34, weight: .medium))
                        .foregroundStyle(Palette.ink).frame(width: 65, height: 65)
                        .background(Palette.pink, in: RoundedRectangle(cornerRadius: 17))
                    Text("Private by design").font(.largeTitle.weight(.semibold))
                    Label("Scanning and text recognition work offline.", systemImage: "text.viewfinder")
                    Label("Your library stays on this device and is excluded from backups.", systemImage: "iphone")
                    Label("You choose when to export a copy and where to save it.", systemImage: "square.and.arrow.up")
                }.frame(maxWidth: 520, alignment: .leading).padding(25)
            }
            .frame(maxWidth: .infinity).background(Palette.paper)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}
