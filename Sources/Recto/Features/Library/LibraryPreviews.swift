import SwiftUI
import RectoCore

#Preview("Library — Jacket") {
    let book = Book(
        contentHash: "preview",
        filePath: "preview.epub",
        fileSizeBytes: 1_000_000,
        title: "The Master and Margarita",
        authors: "Mikhail Bulgakov",
        synopsis: "A visitor arrives in Moscow with a talking black cat and a dangerous manuscript.",
        status: .reading,
        wordCount: 142_000
    )
    let annotation = Annotation(
        bookId: book.id,
        locatorJson: "{}",
        totalProgression: 0.62,
        chapterTitle: "Chapter 7",
        quoteExact: "The manuscript did not burn.",
        noteBody: "Keep this line.",
        colorKey: .ochre,
        deviceId: "preview"
    )
    ZStack {
        RectoColors.bgPrimary.ignoresSafeArea()
        LibraryJacketCard(
            model: LibraryJacketModel(
                book: book,
                progress: 0.62,
                annotation: annotation,
                synopsis: book.synopsis
            ),
            selectedTab: .highlight,
            onSelectTab: { _ in },
            onOpenNotes: {}
        )
        .padding(.horizontal, 22)
        .frame(maxWidth: 420)
    }
}

#Preview("Library — Empty") {
    ZStack {
        RectoColors.bgPrimary.ignoresSafeArea()
        LibraryEmptyState(onImport: {}, onSample: {})
    }
}
