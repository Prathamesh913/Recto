import SwiftUI
import UIKit
import RectoCore
import RectoData

struct ExportRequest: Identifiable, Hashable {
    let id = UUID()
    let bookID: String?
    let bookIDs: Set<String>?
    let title: String

    init(book: Book) {
        bookID = book.id
        bookIDs = nil
        title = book.title
    }

    init(bookID: String?, title: String, bookIDs: Set<String>? = nil) {
        self.bookID = bookID
        self.bookIDs = bookIDs
        self.title = title
    }

    static let library = ExportRequest(bookID: nil, title: "Entire Library")

    static func selected(books: [Book]) -> ExportRequest {
        ExportRequest(
            bookID: nil,
            title: books.count == 1 ? books[0].title : "\(books.count) Selected Books",
            bookIDs: Set(books.map(\.id))
        )
    }
}

struct ExportSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    let request: ExportRequest
    @State private var format: ExportFormat = .markdown
    @State private var inputs: [ExportBookInput] = []
    @State private var renderedText: String = ""
    @State private var isLoading = true
    @State private var isRendering = false
    @State private var errorMessage: String?
    @State private var copied = false
    @State private var shareItem: ShareItem?

    private var highlightCount: Int {
        inputs.reduce(0) { $0 + $1.annotations.count }
    }

    private var bookmarkCount: Int {
        inputs.reduce(0) { $0 + $1.bookmarks.count }
    }

    private var hasContent: Bool {
        highlightCount > 0 || bookmarkCount > 0
    }

    private var summaryLine: String {
        let books = inputs.count
        return [
            "\(highlightCount) \(highlightCount == 1 ? "highlight" : "highlights")",
            "\(bookmarkCount) \(bookmarkCount == 1 ? "bookmark" : "bookmarks")",
            "\(books) \(books == 1 ? "book" : "books")",
        ].joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: request.title,
                subtitle: "Annotations export",
                onClose: { dismiss() }
            )
            ScrollView {
                VStack(alignment: .leading, spacing: RectoSpacing.lg) {
                    VStack(alignment: .leading, spacing: RectoSpacing.xs) {
                        SectionLabel(title: "Format")
                        Picker("Format", selection: $format) {
                            ForEach(ExportFormat.allCases) { option in
                                Text(option.label).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    if isLoading || isRendering {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(isLoading ? "Collecting annotations…" : "Preparing export…")
                                .font(.footnote)
                                .foregroundStyle(RectoColors.textSecondary)
                        }
                        .frame(minHeight: 44)
                    } else if let errorMessage {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(RectoColors.destructive)
                    } else if !hasContent {
                        EmptyStateMessage(
                            headline: "No annotations yet.",
                            message: "Highlights, notes, and bookmarks you add will export here."
                        )
                    } else {
                        Text(summaryLine)
                            .font(.footnote)
                            .foregroundStyle(RectoColors.textSecondary)
                            .monospacedDigit()
                        VStack(alignment: .leading, spacing: RectoSpacing.sm) {
                            HairlineDivider()
                            SectionLabel(title: "Preview")
                            Text(previewSnippet)
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(RectoColors.textPrimary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.bottom, RectoSpacing.xl)
            }

            VStack(spacing: RectoSpacing.xs) {
                HairlineDivider()
                HStack(spacing: RectoSpacing.sm) {
                    Button {
                        copyToClipboard()
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(RectoSecondaryButtonStyle())
                    .disabled(!hasContent || isLoading || isRendering)
                    .opacity(hasContent ? 1 : 0.45)

                    Button {
                        Task { @MainActor in await shareExport() }
                    } label: {
                        Label("Share / Save", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(RectoPrimaryButtonStyle())
                    .disabled(!hasContent || isLoading || isRendering)
                    .opacity(hasContent ? 1 : 0.45)
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.top, RectoSpacing.sm)
                .padding(.bottom, RectoSpacing.md)
            }
            .background(RectoColors.bgElevated)
        }
        .background(RectoColors.bgElevated.ignoresSafeArea())
        .task {
            await loadInputs()
            await render()
        }
        .onChange(of: format) { _, _ in
            Task { await render() }
        }
        .onChange(of: errorMessage) { _, message in
            if let message { RectoAccessibility.announce(message) }
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
                .rectoAppGrayscale()
        }
    }

    private var previewSnippet: String {
        String(renderedText.prefix(1500))
    }

    @MainActor
    private func loadInputs() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let container = appModel.container
            if let bookID = request.bookID {
                guard let book = try await container.bookRepo.book(id: bookID) else {
                    errorMessage = "This book is no longer in your library."
                    inputs = []
                    return
                }
                let annotations = try await container.annotationRepo.annotations(forBookID: bookID)
                let bookmarks = try await container.annotationRepo.bookmarks(forBookID: bookID)
                inputs = [ExportBookInput(book: book, annotations: annotations, bookmarks: bookmarks)]
            } else {
                let allBooks = try await container.bookRepo.allBooks()
                let books = allBooks
                    .filter { request.bookIDs == nil || request.bookIDs!.contains($0.id) }
                    .sorted { $0.sortTitle.localizedCaseInsensitiveCompare($1.sortTitle) == .orderedAscending }
                var collected: [ExportBookInput] = []
                for book in books {
                    let annotations = try await container.annotationRepo.annotations(forBookID: book.id)
                    let bookmarks = try await container.annotationRepo.bookmarks(forBookID: book.id)
                    collected.append(ExportBookInput(book: book, annotations: annotations, bookmarks: bookmarks))
                }
                inputs = collected
            }
            errorMessage = nil
        } catch {
            errorMessage = "Could not load annotations for export."
            inputs = []
        }
    }

    @MainActor
    private func render() async {
        guard !inputs.isEmpty else {
            renderedText = ""
            return
        }
        isRendering = true
        defer { isRendering = false }
        let currentFormat = format
        let currentInputs = inputs
        let generatedAt = Date()
        let text = await Task.detached(priority: .userInitiated) {
            ExportComposer.string(format: currentFormat, inputs: currentInputs, generatedAt: generatedAt)
        }.value
        renderedText = text
    }

    @MainActor
    private func copyToClipboard() {
        guard !renderedText.isEmpty else { return }
        UIPasteboard.general.string = renderedText
        copied = true
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            copied = false
        }
    }

    @MainActor
    private func shareExport() async {
        guard !inputs.isEmpty else { return }
        let currentFormat = format
        let currentInputs = inputs
        let generatedAt = Date()
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RectoExports", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let filename = ExportComposer.suggestedFilename(format: currentFormat, inputs: currentInputs)
            let url = directory.appendingPathComponent(filename)
            try? FileManager.default.removeItem(at: url)
            let data = await Task.detached(priority: .userInitiated) {
                ExportComposer.data(format: currentFormat, inputs: currentInputs, generatedAt: generatedAt)
            }.value
            try data.write(to: url, options: [.atomic])
            shareItem = ShareItem(url: url)
        } catch {
            errorMessage = "Could not prepare the export file."
        }
    }
}
