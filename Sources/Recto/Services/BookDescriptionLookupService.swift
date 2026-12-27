import Foundation
import RectoCore

enum BookDescriptionLookupResult: Equatable {
    case found(String)
    case notFound
}

enum BookDescriptionLookupError: Error, Equatable {
    case invalidQuery
    case offline(source: String)
    case timedOut(source: String)
    case busy(source: String)
    case unavailable(source: String)
    case invalidResponse(source: String)

    var userMessage: String {
        switch self {
        case .invalidQuery:
            return "This book doesn’t have enough title metadata to look up."
        case let .offline(source):
            return "Couldn’t reach \(source). Check your connection."
        case let .timedOut(source):
            return "\(source) took too long to respond."
        case let .busy(source):
            return "\(source) is busy. Try again in a moment."
        case let .unavailable(source):
            return "\(source) is unavailable right now."
        case let .invalidResponse(source):
            return "\(source) returned an unexpected response."
        }
    }
}

/// On-demand description lookup against free, keyless public APIs.
/// - EPUB books use Open Library (`openlibrary.org`).
/// - CBZ comics, manga, and manhwa use AniList, Marvel/DC/Image Fandom wikis,
///   and Wikipedia, ordered by local publisher/language metadata.
struct BookDescriptionLookupService: Sendable {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func lookup(for book: Book) async throws -> BookDescriptionLookupResult {
        switch book.format {
        case .epub:
            return try await lookup(title: book.title, authors: book.authors)
        case .cbz:
            return try await lookupComic(
                title: book.title,
                seriesName: book.seriesName,
                seriesIndex: book.seriesIndex,
                publisher: book.publisher,
                language: book.language
            )
        }
    }

    func lookup(title: String, authors: String) async throws -> BookDescriptionLookupResult {
        guard let searchURL = BookDescriptionLookup.searchURL(title: title) else {
            throw BookDescriptionLookupError.invalidQuery
        }
        guard let searchData = try await fetch(searchURL, source: "Open Library") else {
            return .notFound
        }
        let candidates = BookDescriptionLookup.parseSearchResponse(searchData)
        guard let candidate = BookDescriptionLookup.bestCandidate(
            title: title,
            authors: authors,
            candidates: candidates
        ),
              let workURL = BookDescriptionLookup.workURL(forKey: candidate.key)
        else {
            return .notFound
        }

        guard let workData = try await fetch(workURL, source: "Open Library") else {
            return .notFound
        }
        guard let description = BookDescriptionLookup.parseWorkDescription(workData) else {
            return .notFound
        }
        return .found(description)
    }

    // MARK: - Comics, manga & manhwa

    private func lookupComic(
        title: String,
        seriesName: String?,
        seriesIndex: Double?,
        publisher: String?,
        language: String?
    ) async throws -> BookDescriptionLookupResult {
        let baseTitle = ComicDescriptionLookup.baseTitle(from: title, seriesName: seriesName)
        guard !baseTitle.isEmpty else {
            throw BookDescriptionLookupError.invalidQuery
        }

        let sources = ComicDescriptionLookup.orderedSources(
            publisher: publisher,
            language: language
        )
        var lastError: BookDescriptionLookupError?
        var sawResponse = false

        for source in sources {
            try Task.checkCancellation()
            do {
                if let description = try await fetchComicDescription(
                    from: source,
                    title: title,
                    baseTitle: baseTitle,
                    seriesName: seriesName,
                    seriesIndex: seriesIndex
                ) {
                    return .found(description)
                }
                sawResponse = true
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as BookDescriptionLookupError {
                lastError = error
            }
        }

        // Only surface a network failure if every source failed to respond;
        // if at least one answered with no match, treat it as not found.
        if !sawResponse, let lastError {
            throw lastError
        }
        return .notFound
    }

    private func fetchComicDescription(
        from source: ComicDescriptionSource,
        title: String,
        baseTitle: String,
        seriesName: String?,
        seriesIndex: Double?
    ) async throws -> String? {
        switch source {
        case .aniList:
            return try await fetchAniList(title: title, baseTitle: baseTitle, seriesName: seriesName)
        case .marvelFandom, .dcFandom, .imageFandom:
            return try await fetchFandom(
                source: source,
                title: title,
                seriesName: seriesName,
                seriesIndex: seriesIndex
            )
        case .wikipedia:
            return try await fetchWikipedia(title: title, baseTitle: baseTitle, seriesName: seriesName)
        }
    }

    private func fetchAniList(
        title: String,
        baseTitle: String,
        seriesName: String?
    ) async throws -> String? {
        guard let body = ComicDescriptionLookup.aniListRequestBody(query: baseTitle) else {
            return nil
        }
        var request = URLRequest(url: ComicDescriptionLookup.aniListEndpoint)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Recto/1.0 (iOS; local-first book reader)", forHTTPHeaderField: "User-Agent")

        guard let data = try await send(request, source: ComicDescriptionSource.aniList.label) else {
            return nil
        }
        let candidates = ComicDescriptionLookup.parseAniListResponse(data)
        return ComicDescriptionLookup.bestAniListCandidate(
            title: title,
            seriesName: seriesName,
            candidates: candidates
        )
    }

    private func fetchFandom(
        source: ComicDescriptionSource,
        title: String,
        seriesName: String?,
        seriesIndex: Double?
    ) async throws -> String? {
        let primaryQuery = ComicDescriptionLookup.fandomQuery(
            title: title,
            seriesName: seriesName,
            seriesIndex: seriesIndex
        )
        let fallbackBase = ComicDescriptionLookup.baseTitle(from: title, seriesName: seriesName)
        var queries: [String] = []
        if let primaryQuery, !primaryQuery.isEmpty {
            queries.append(primaryQuery)
        }
        if !fallbackBase.isEmpty, fallbackBase != primaryQuery {
            queries.append(fallbackBase)
        }

        for query in queries {
            try Task.checkCancellation()
            guard let searchURL = ComicDescriptionLookup.fandomSearchURL(source: source, query: query),
                  let searchData = try await fetch(searchURL, source: source.label)
            else { continue }

            let candidates = ComicDescriptionLookup.parseFandomSearchTitles(searchData)
            let ranked = ComicDescriptionLookup.rankedFandomTitles(
                title: title,
                seriesName: seriesName,
                seriesIndex: seriesIndex,
                candidates: candidates
            )
            // Try up to the top 4 matching pages so an empty volume stub
            // (e.g. `Vol 1`) falls through to the issue page (`Vol 1 1`).
            for candidateTitle in ranked.prefix(4) {
                try Task.checkCancellation()
                guard let pageURL = ComicDescriptionLookup.fandomPageURL(source: source, title: candidateTitle),
                      let pageData = try await fetch(pageURL, source: source.label)
                else { continue }
                if let description = ComicDescriptionLookup.parseFandomDescription(pageData) {
                    return description
                }
            }
        }
        return nil
    }

    private func fetchWikipedia(
        title: String,
        baseTitle: String,
        seriesName: String?
    ) async throws -> String? {
        guard let searchURL = ComicDescriptionLookup.wikipediaSearchURL(query: baseTitle),
              let searchData = try await fetch(searchURL, source: ComicDescriptionSource.wikipedia.label)
        else { return nil }

        let candidates = ComicDescriptionLookup.parseFandomSearchTitles(searchData)
        guard let bestTitle = ComicDescriptionLookup.bestWikipediaTitle(
            title: title,
            seriesName: seriesName,
            candidates: candidates
        ),
              let summaryURL = ComicDescriptionLookup.wikipediaSummaryURL(title: bestTitle),
              let summaryData = try await fetch(summaryURL, source: ComicDescriptionSource.wikipedia.label)
        else { return nil }

        return ComicDescriptionLookup.parseWikipediaSummary(summaryData)
    }

    // MARK: - HTTP

    /// Returns `nil` for a 404 so a missing remote entry reads as "not found"
    /// rather than a connection failure.
    private func fetch(_ url: URL, source: String) async throws -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Recto/1.0 (iOS; local-first book reader)", forHTTPHeaderField: "User-Agent")
        return try await send(request, source: source)
    }

    private func send(_ request: URLRequest, source: String) async throws -> Data? {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw BookDescriptionLookupError.invalidResponse(source: source)
            }
            switch http.statusCode {
            case 200...299:
                return data
            case 404:
                return nil
            case 429:
                throw BookDescriptionLookupError.busy(source: source)
            case 500...599:
                throw BookDescriptionLookupError.unavailable(source: source)
            default:
                throw BookDescriptionLookupError.invalidResponse(source: source)
            }
        } catch let error as BookDescriptionLookupError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                throw CancellationError()
            case .timedOut:
                throw BookDescriptionLookupError.timedOut(source: source)
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
                 .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff,
                 .dataNotAllowed, .secureConnectionFailed:
                throw BookDescriptionLookupError.offline(source: source)
            default:
                throw BookDescriptionLookupError.offline(source: source)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw BookDescriptionLookupError.invalidResponse(source: source)
        }
    }
}
