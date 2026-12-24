import SwiftUI
import UIKit
import RectoCore
import RectoData

/// Root-level Add sheet opened by the trailing plus tab. Offers the same
/// actions as the Library's existing Add menu: EPUB/CBZ import, Kindle
/// highlights, Goodreads history, Reading List and collection organizing.
struct AddFlowSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var documentPicker = BookDocumentPicker()
    @State private var kindlePicker = KindleNotebookPicker()
    @State private var goodreadsPicker = CopyDocumentPicker()
    @State private var showReadingList = false
    @State private var showCollections = false
    @State private var placeholderCount = 0

    var body: some View {
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                SheetHeader(
                    title: "Add",
                    subtitle: "Import books or organize your library",
                    onClose: { dismiss() }
                )
                HairlineDivider()
                ScrollView {
                    VStack(spacing: 10) {
                        actionRow(
                            title: "Import Book",
                            subtitle: "Choose DRM-free EPUB or CBZ files from Files",
                            systemImage: "book"
                        ) {
                            presentImporter()
                        }

                        actionRow(
                            title: "Import Kindle Highlights",
                            subtitle: "Bring in highlights from a Kindle notebook export",
                            systemImage: "square.and.arrow.down"
                        ) {
                            presentKindleImporter()
                        }
                        .disabled(appModel.importing)

                        actionRow(
                            title: "Import Goodreads History",
                            subtitle: "Import your Goodreads library export",
                            systemImage: "star.circle"
                        ) {
                            presentGoodreadsImporter()
                        }
                        .disabled(appModel.importing)

                        actionRow(
                            title: placeholderCount > 0
                                ? "Reading List (\(placeholderCount))"
                                : "Reading List",
                            subtitle: "Want-to-read titles not in your library yet",
                            systemImage: "bookmark"
                        ) {
                            showReadingList = true
                        }

                        actionRow(
                            title: "Create Collection",
                            subtitle: "Group books into collections and tags",
                            systemImage: "folder.badge.plus"
                        ) {
                            showCollections = true
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(26)
        .presentationBackground(RectoColors.bgPrimary)
        .sheet(isPresented: $showReadingList) {
            ReadingListSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(26)
                .presentationBackground(RectoColors.bgPrimary)
                .rectoAppGrayscale()
        }
        .sheet(isPresented: $showCollections) {
            CollectionsSheet(selectedID: nil) { _ in }
                .rectoAppGrayscale()
        }
        .task(id: appModel.dataRevision) {
            placeholderCount = (try? await appModel.container.bookRepo.countPlaceholderBooks()) ?? 0
        }
    }

    private func actionRow(
        title: String,
        subtitle: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(RectoColors.accent)
                    .frame(width: 40, height: 40)
                    .background(RectoColors.accent.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RectoColors.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(RectoColors.textSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(RectoColors.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(RectoColors.bgElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
        .accessibilityHint(subtitle)
    }

    private func presentImporter() {
        guard !appModel.importing else { return }
        documentPicker.present { urls in
            Task { @MainActor in
                // Let the Files picker finish dismissing before the Add sheet
                // closes and the import starts.
                try? await Task.sleep(nanoseconds: 220_000_000)
                dismiss()
                await appModel.importURLs(urls)
            }
        }
    }

    private func presentKindleImporter() {
        guard !appModel.importing else { return }
        kindlePicker.present { urls in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 220_000_000)
                dismiss()
                for url in urls {
                    await appModel.importKindleNotebook(from: url)
                }
            }
        }
    }

    private func presentGoodreadsImporter() {
        guard !appModel.importing else { return }
        goodreadsPicker.present(contentTypes: [.data]) { urls in
            guard let url = urls.first else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 220_000_000)
                dismiss()
                await appModel.importGoodreadsHistory(from: url)
            }
        }
    }
}
