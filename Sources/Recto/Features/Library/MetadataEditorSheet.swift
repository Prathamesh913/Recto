import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit
import RectoCore
import RectoData

struct MetadataEditorSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    let book: Book

    @State private var title: String
    @State private var authors: String
    @State private var seriesName: String
    @State private var seriesIndexText: String
    @State private var synopsis: String
    @State private var status: BookStatus
    @State private var rating: Int
    @State private var dateRead: String
    @State private var review: String
    @State private var tagsText: String
    @State private var selectedCollectionIDs: Set<String>

    @State private var availableCollections: [Collection] = []
    @State private var showPhotoPicker = false
    @State private var newCoverData: Data?
    @State private var showCoverImporter = false
    @State private var isLoading = true
    private enum Field {
        case title
        case seriesIndex
    }

    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var focusedField: Field?

    init(book: Book) {
        self.book = book
        _title = State(initialValue: book.title)
        _authors = State(initialValue: book.authors)
        _seriesName = State(initialValue: book.seriesName ?? "")
        _seriesIndexText = State(initialValue: book.seriesIndex.map { BookSorting.formatSeriesIndex($0) } ?? "")
        _synopsis = State(initialValue: book.synopsis ?? "")
        _status = State(initialValue: book.status)
        _rating = State(initialValue: book.rating ?? 0)
        _dateRead = State(initialValue: book.dateRead ?? "")
        _review = State(initialValue: book.review ?? "")
        _tagsText = State(initialValue: "")
        _selectedCollectionIDs = State(initialValue: [])
    }

    private var previewImage: UIImage? {
        guard let newCoverData else { return nil }
        return UIImage(data: newCoverData)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                    .font(.body)
                    .foregroundStyle(RectoColors.textSecondary)
                    .frame(minWidth: 60, minHeight: 44, alignment: .leading)
                Spacer()
                Text("Edit Details")
                    .font(.headline)
                    .foregroundStyle(RectoColors.textPrimary)
                Spacer()
                Button {
                    Task { await save() }
                } label: {
                    if isSaving {
                        ProgressView().controlSize(.small).frame(minWidth: 60, minHeight: 44)
                    } else {
                        Text("Save")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RectoColors.accent)
                            .frame(minWidth: 60, minHeight: 44, alignment: .trailing)
                    }
                }
                .disabled(isSaving || isLoading)
            }
            .padding(.horizontal, RectoSpacing.md)
            .padding(.top, RectoSpacing.xs)
            HairlineDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: RectoSpacing.lg) {
                    coverSection
                    identitySection
                    seriesSection
                    statusSection
                    readingHistorySection
                    synopsisSection
                    collectionsSection
                    tagsSection
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(RectoColors.destructive)
                    }
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.vertical, RectoSpacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(RectoColors.bgElevated.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task { await loadOrganizerData() }
        .onChange(of: errorMessage) { _, message in
            if let message { RectoAccessibility.announce(message) }
        }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPickerView { data in
                newCoverData = data
            }
            .ignoresSafeArea()
            .rectoAppGrayscale()
        }
        .fileImporter(
            isPresented: $showCoverImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            guard case let .success(urls) = result, let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.86) {
                newCoverData = jpeg
            }
        }
    }

    // MARK: Sections

    private var coverSection: some View {
        HStack(alignment: .top, spacing: RectoSpacing.md) {
            ZStack {
                if let previewImage {
                    Image(uiImage: previewImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    CoverView(book: book, coverURL: appModel.container.fileStore.coverURL(for: book))
                }
            }
            .frame(width: 96, height: 144)
            .clipShape(RoundedRectangle(cornerRadius: RectoRadius.cover, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: RectoRadius.cover, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            )

            VStack(alignment: .leading, spacing: RectoSpacing.xs) {
                SectionLabel(title: "Cover")
                Button {
                    showPhotoPicker = true
                } label: {
                    Label("Choose from Photos", systemImage: "photo")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(RectoSecondaryButtonStyle())
                Button {
                    showCoverImporter = true
                } label: {
                    Label("Choose from Files", systemImage: "folder")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(RectoSecondaryButtonStyle())
                if newCoverData != nil {
                    Button("Clear Selection") {
                        newCoverData = nil
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(RectoColors.textSecondary)
                    .frame(minHeight: 44)
                }
                Text("Your original EPUB isn't changed.")
                    .font(.caption)
                    .foregroundStyle(RectoColors.textSecondary)
            }
        }
    }

    private var identitySection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.sm) {
            rectoField("Title") {
                TextField("Title", text: $title)
                    .textInputAutocapitalization(.words)
                    .focused($focusedField, equals: .title)
            }
            rectoField("Author") {
                TextField("Author", text: $authors)
                    .textInputAutocapitalization(.words)
            }
        }
    }

    private var seriesSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.sm) {
            HStack(alignment: .bottom, spacing: RectoSpacing.sm) {
                rectoField("Series") {
                    TextField("Series name", text: $seriesName)
                        .textInputAutocapitalization(.words)
                }
                rectoField("Index") {
                    TextField("#", text: $seriesIndexText)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .seriesIndex)
                        .frame(width: 64)
                }
            }
        }
    }

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Reading status")
            Picker("Reading status", selection: $status) {
                ForEach(BookStatus.allCases, id: \.self) { option in
                    Text(option.label).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var readingHistorySection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.sm) {
            rectoField("Rating") {
                HStack(spacing: 0) {
                    ForEach(1...5, id: \.self) { star in
                        Button {
                            rating = rating == star ? 0 : star
                        } label: {
                            Image(systemName: star <= rating ? "star.fill" : "star")
                                .font(.system(size: 19, weight: .regular))
                                .foregroundStyle(star <= rating ? RectoColors.accent : RectoColors.textSecondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(star) \(star == 1 ? "star" : "stars")")
                        .accessibilityAddTraits(rating == star ? .isSelected : [])
                    }
                    Spacer(minLength: 8)
                    Text(rating == 0 ? "Not rated" : "\(rating) of 5")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(RectoColors.textSecondary)
                }
            }
            rectoField("Completed") {
                TextField("YYYY-MM-DD", text: $dateRead)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            VStack(alignment: .leading, spacing: RectoSpacing.xs) {
                SectionLabel(title: "Review")
                ZStack(alignment: .topLeading) {
                    if review.isEmpty {
                        Text("Review or personal notes")
                            .font(.body)
                            .foregroundStyle(RectoColors.textSecondary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $review)
                        .frame(minHeight: 80)
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                }
                .padding(8)
                .background(RectoColors.bgSubtle)
                .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
            }
        }
    }

    private var synopsisSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Description")
            ZStack(alignment: .topLeading) {
                if synopsis.isEmpty {
                    Text("Description")
                        .font(.body)
                        .foregroundStyle(RectoColors.textSecondary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $synopsis)
                    .frame(minHeight: 96)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
            }
            .padding(8)
            .background(RectoColors.bgSubtle)
            .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
        }
    }

    private var collectionsSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Collections")
            if availableCollections.isEmpty {
                Text("No collections yet. Create one from the Library.")
                    .font(.footnote)
                    .foregroundStyle(RectoColors.textSecondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(availableCollections) { collection in
                        let isOn = selectedCollectionIDs.contains(collection.id)
                        Button {
                            if isOn {
                                selectedCollectionIDs.remove(collection.id)
                            } else {
                                selectedCollectionIDs.insert(collection.id)
                            }
                        } label: {
                            HStack(spacing: RectoSpacing.sm) {
                                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 17, weight: .regular))
                                    .foregroundStyle(isOn ? RectoColors.accent : RectoColors.textSecondary)
                                Text(collection.name)
                                    .font(.body)
                                    .foregroundStyle(RectoColors.textPrimary)
                                Spacer()
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if collection.id != availableCollections.last?.id {
                            HairlineDivider()
                        }
                    }
                }
                .padding(.horizontal, RectoSpacing.sm)
                .background(RectoColors.bgSubtle)
                .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
            }
        }
    }

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            rectoField("Tags") {
                TextField("Comma-separated tags", text: $tagsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
    }

    @ViewBuilder
    private func rectoField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: label)
            content()
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(RectoColors.bgSubtle)
                .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
        }
    }

    // MARK: Data

    @MainActor
    private func loadOrganizerData() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let repo = appModel.container.bookRepo
            availableCollections = try await repo.collections()
            selectedCollectionIDs = Set(try await repo.collections(forBookID: book.id).map(\.id))
            tagsText = try await repo.tags(forBookID: book.id).map(\.name).joined(separator: ", ")
            errorMessage = nil
        } catch {
            errorMessage = "Could not load collections and tags."
        }
    }

    @MainActor
    private func save() async {
        errorMessage = nil
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            errorMessage = "Title cannot be empty."
            focusedField = .title
            return
        }
        let trimmedAuthors = authors.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalAuthors = trimmedAuthors.isEmpty ? "Unknown" : trimmedAuthors
        let trimmedSeries = seriesName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedIndex = seriesIndexText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let parsedIndex = normalizedIndex.isEmpty ? nil : Double(normalizedIndex)
        if !normalizedIndex.isEmpty && parsedIndex == nil {
            errorMessage = "Series index must be a number."
            focusedField = .seriesIndex
            return
        }
        let trimmedSynopsis = synopsis.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDate = dateRead.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDate = trimmedDate.isEmpty ? nil : GoodreadsHistoryParser.normalizeDate(trimmedDate)
        if !trimmedDate.isEmpty, normalizedDate == nil {
            errorMessage = "Completed date must be a valid date in YYYY-MM-DD format."
            return
        }
        let trimmedReview = review.trimmingCharacters(in: .whitespacesAndNewlines)

        isSaving = true
        defer { isSaving = false }
        do {
            let container = appModel.container
            var updated = book
            updated.title = trimmedTitle
            updated.sortTitle = BookSorting.sortTitle(for: trimmedTitle)
            updated.authors = finalAuthors
            updated.sortAuthor = BookSorting.sortAuthor(for: finalAuthors)
            updated.seriesName = trimmedSeries.isEmpty ? nil : trimmedSeries
            updated.seriesIndex = parsedIndex
            updated.synopsis = trimmedSynopsis.isEmpty ? nil : trimmedSynopsis
            updated.status = status
            updated.rating = (1...5).contains(rating) ? rating : nil
            updated.dateRead = normalizedDate
            updated.review = trimmedReview.isEmpty ? nil : trimmedReview
            updated.updatedAtMs = nowMs()

            if let newCoverData {
                let newPath = try container.fileStore.saveUserCoverData(
                    newCoverData,
                    hash: book.contentHash,
                    replacing: book.coverPath
                )
                updated.coverPath = newPath
            }

            try await container.bookRepo.saveBook(updated)
            let tags = tagsText.split(separator: ",").map { String($0) }
            _ = try await container.bookRepo.setTags(bookID: book.id, names: tags)
            try await container.bookRepo.setCollections(bookID: book.id, collectionIDs: selectedCollectionIDs)
            CoverImageCache.shared.invalidate()
            appModel.bumpDataRevision()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
