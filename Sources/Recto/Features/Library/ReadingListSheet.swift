import SwiftUI
import RectoCore

/// Separate home for want-to-read titles that don't have a book file in the
/// Library yet (including unmatched Goodreads to-read entries). They never
/// enter the Library, Reel, Index, scrubber or status counts until attached.
struct ReadingListSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var entries: [Book] = []
    @State private var isLoading = true
    @State private var attachingBookID: String?
    @State private var picker = CopyDocumentPicker()
    private let coverService = BookCoverLookupService()

    var body: some View {
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                SheetHeader(
                    title: "Reading List",
                    subtitle: subtitle,
                    onClose: { dismiss() }
                )
                HairlineDivider()
                content
            }
        }
        .task(id: appModel.dataRevision) {
            await reload()
            await loadMissingCovers()
        }
    }

    private var subtitle: String {
        if isLoading && entries.isEmpty { return "Loading saved titles…" }
        let count = entries.count
        return "\(count) \(count == 1 ? "title" : "titles") to read · not in your book library yet"
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && entries.isEmpty {
            ProgressView()
                .padding(.top, 48)
            Spacer()
        } else if entries.isEmpty {
            Spacer()
            EmptyStateMessage(
                headline: "Reading list is empty.",
                message: "Unmatched Goodreads to-read titles appear here, separate from your book library. Import a Goodreads library CSV from Settings → Reading History to add some."
            )
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(entries) { book in
                        row(for: book)
                        HairlineDivider()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
        }
    }

    private func row(for book: Book) -> some View {
        let isAttaching = attachingBookID == book.id
        return Button {
            presentAttachPicker(for: book)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                CoverView(
                    book: book,
                    coverURL: appModel.container.fileStore.coverURL(for: book),
                    progress: 0
                )
                .frame(width: 38, height: 57)

                VStack(alignment: .leading, spacing: 3) {
                    Text(book.title)
                        .font(RectoType.editorialTitle(15))
                        .tracking(-0.2)
                        .foregroundStyle(RectoColors.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(book.authors)
                        .font(.footnote)
                        .foregroundStyle(RectoColors.textSecondary)
                        .lineLimit(1)
                    if let rating = book.rating {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .accessibilityHidden(true)
                            Text("\(rating)/5")
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                        }
                        .foregroundStyle(RectoColors.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isAttaching {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 36, height: 44)
                } else {
                    Image(systemName: "paperclip")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RectoColors.accent)
                        .frame(width: 34, height: 34)
                        .background(RectoColors.bgSubtle, in: Circle())
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(attachingBookID != nil)
        .opacity(attachingBookID != nil && !isAttaching ? 0.5 : 1)
        .contextMenu {
            Button {
                presentAttachPicker(for: book)
            } label: {
                Label("Attach Book…", systemImage: "paperclip")
            }
            Divider()
            Button(role: .destructive) {
                remove(book)
            } label: {
                Label("Remove from Reading List", systemImage: "trash")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: book))
        .accessibilityHint("Attaches an EPUB or CBZ and moves this title into your library.")
        .accessibilityAddTraits(.isButton)
    }

    private func accessibilityLabel(for book: Book) -> String {
        var label = "\(book.title), by \(book.authors)"
        if let rating = book.rating {
            label += ", rated \(rating) of 5"
        }
        return label
    }

    @MainActor
    private func loadMissingCovers() async {
        let missing = entries.filter {
            $0.coverPath == nil || appModel.container.fileStore.coverURL(for: $0) == nil
        }
        guard !missing.isEmpty else { return }
        let service = coverService
        await withTaskGroup(of: (String, Data?).self) { group in
            var nextIndex = 0
            let concurrency = min(3, missing.count)

            func enqueueNext() {
                guard nextIndex < missing.count else { return }
                let book = missing[nextIndex]
                nextIndex += 1
                group.addTask {
                    let data = await service.coverData(
                        title: book.title,
                        authors: book.authors,
                        isbn: book.isbn
                    )
                    return (book.id, data)
                }
            }

            for _ in 0..<concurrency { enqueueNext() }

            while let (bookID, data) = await group.next() {
                if Task.isCancelled {
                    group.cancelAll()
                    return
                }
                if let data {
                    await applyCover(data, for: bookID)
                }
                enqueueNext()
            }
        }
    }

    @MainActor
    private func applyCover(_ data: Data, for bookID: String) async {
        let container = appModel.container
        guard var current = try? await container.bookRepo.book(id: bookID),
              current.isPlaceholderEntry,
              current.coverPath == nil
                || current.coverPath?.isEmpty == true
                || container.fileStore.coverURL(for: current) == nil,
              let relativePath = try? container.fileStore.saveCoverData(data, hash: current.contentHash)
        else { return }
        current.coverPath = relativePath
        current.updatedAtMs = nowMs()
        do {
            try await container.bookRepo.saveBook(current)
        } catch {
            return
        }
        if let index = entries.firstIndex(where: { $0.id == current.id }) {
            entries[index] = current
        }
    }

    private func presentAttachPicker(for book: Book) {
        guard attachingBookID == nil else { return }
        picker.present(contentTypes: [.data]) { urls in
            guard let url = urls.first else { return }
            Task { @MainActor in
                attachingBookID = book.id
                await appModel.attachBook(to: book, from: url)
                attachingBookID = nil
                await reload()
            }
        }
    }

    private func remove(_ book: Book) {
        Task { @MainActor in
            let container = appModel.container
            _ = try? await container.bookRepo.deleteBook(id: book.id)
            container.fileStore.deleteBookFiles(hash: book.contentHash)
            appModel.bumpDataRevision()
            await reload()
            appModel.showToast("Removed \(book.title) from Reading List.")
        }
    }

    @MainActor
    private func reload() async {
        let loaded = (try? await appModel.container.bookRepo.placeholderBooks()) ?? []
        entries = loaded
        isLoading = false
    }
}
