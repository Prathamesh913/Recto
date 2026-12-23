import Foundation
import Observation
import RectoCore
import RectoData

struct LibraryQueryKey: Hashable {
    let filter: LibraryFilter
    let collectionFilterID: String?
    let sort: LibrarySort
    let ascending: Bool
    let ratingFilter: LibraryRatingFilter
    let completionFilter: LibraryCompletionFilter
    let reviewFilter: LibraryReviewFilter
    let revision: Int
}

@MainActor
@Observable
final class LibraryViewModel {
    var books: [Book] = []
    var allBooks: [Book] = []
    var progressByBook: [String: Double] = [:]
    var readingSecondsByBook: [String: Int] = [:]
    var latestAnnotations: [String: Annotation] = [:]
    var collections: [Collection] = []
    var collectionIDsByBook: [String: Set<String>] = [:]
    var totalBookCount: Int = 0
    var placeholderBookCount: Int = 0

    var filter: LibraryFilter = .all
    var collectionFilterID: String? = nil
    var sort: LibrarySort = .recentlyRead
    var ascending: Bool = false
    var ratingFilter: LibraryRatingFilter = .any
    var completionFilter: LibraryCompletionFilter = .any
    var reviewFilter: LibraryReviewFilter = .any

    var isLoading: Bool = false
    var hasLoaded: Bool = false
    var errorMessage: String?

    func queryKey(revision: Int) -> LibraryQueryKey {
        LibraryQueryKey(
            filter: filter,
            collectionFilterID: collectionFilterID,
            sort: sort,
            ascending: ascending,
            ratingFilter: ratingFilter,
            completionFilter: completionFilter,
            reviewFilter: reviewFilter,
            revision: revision
        )
    }

    var activeCollection: Collection? {
        guard let collectionFilterID else { return nil }
        return collections.first { $0.id == collectionFilterID }
    }

    var hasActiveFilters: Bool {
        filter != .all || collectionFilterID != nil
            || ratingFilter != .any || completionFilter != .any || reviewFilter != .any
    }

    func count(for filter: LibraryFilter) -> Int {
        switch filter {
        case .all:
            return allBooks.count
        case .reading:
            return allBooks.reduce(0) { $0 + ($1.status == .reading ? 1 : 0) }
        case .unread:
            return allBooks.reduce(0) { $0 + ($1.status == .unread ? 1 : 0) }
        case .finished:
            return allBooks.reduce(0) { $0 + ($1.status == .finished ? 1 : 0) }
        case .unassigned:
            return allBooks.reduce(0) { partial, book in
                let memberships = collectionIDsByBook[book.id] ?? []
                return partial + (memberships.isEmpty ? 1 : 0)
            }
        }
    }

    /// Clamped progress used by the Reel, scrubber preview and Jacket card.
    /// Finished books always present as complete; unread books as zero.
    func progress(for book: Book) -> Double {
        switch book.status {
        case .unread:
            return 0
        case .finished:
            return 1
        case .reading:
            return min(max(progressByBook[book.id] ?? 0, 0), 1)
        }
    }

    /// Latest annotation for started/finished books; unread books never
    /// surface highlights, even if legacy data contains one.
    func latestAnnotation(for book: Book) -> Annotation? {
        guard book.status != .unread else { return nil }
        return latestAnnotations[book.id]
    }

    func reload(container: AppContainer) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let repo = container.bookRepo
            let selectedFilter = filter
            let selectedCollection = collectionFilterID
            let selectedSort = sort
            let isAscending = ascending
            let selectedRatingFilter = ratingFilter
            let selectedCompletionFilter = completionFilter
            let selectedReviewFilter = reviewFilter

            async let booksTask = repo.library(
                filter: selectedFilter,
                collectionID: selectedCollection,
                search: "",
                sort: selectedSort,
                ascending: isAscending,
                ratingFilter: selectedRatingFilter,
                completionFilter: selectedCompletionFilter,
                reviewFilter: selectedReviewFilter
            )
            async let allBooksTask = repo.allBooks()
            async let progressTask = repo.allProgress()
            async let readingSecondsTask = repo.readingSecondsByBook()
            async let annotationsTask = container.annotationRepo.allAnnotations()
            async let collectionsTask = repo.collections()
            async let membershipsTask = repo.collectionIDsByBook()
            async let countTask = repo.countBooks()
            async let placeholderCountTask = repo.countPlaceholderBooks()

            let (loadedBooks, loadedAllBooks, progressRows, readingSeconds, annotations, loadedCollections, memberships, count, placeholderCount) = try await (
                booksTask, allBooksTask, progressTask, readingSecondsTask, annotationsTask, collectionsTask, membershipsTask, countTask, placeholderCountTask
            )
            guard !Task.isCancelled else { return }

            var latest: [String: Annotation] = [:]
            for annotation in annotations where latest[annotation.bookId] == nil {
                latest[annotation.bookId] = annotation
            }

            books = loadedBooks
            allBooks = loadedAllBooks
            progressByBook = Dictionary(
                progressRows.map { ($0.bookId, $0.totalProgression) },
                uniquingKeysWith: { _, last in last }
            )
            readingSecondsByBook = readingSeconds
            latestAnnotations = latest
            collections = loadedCollections
            collectionIDsByBook = memberships
            totalBookCount = count
            placeholderBookCount = placeholderCount
            errorMessage = nil
            hasLoaded = true

            if let selectedCollection, !loadedCollections.contains(where: { $0.id == selectedCollection }) {
                collectionFilterID = nil
            }
        } catch {
            if Task.isCancelled { return }
            errorMessage = "Could not load the library."
        }
    }

    func clearFilters() {
        filter = .all
        collectionFilterID = nil
        ratingFilter = .any
        completionFilter = .any
        reviewFilter = .any
    }
}
