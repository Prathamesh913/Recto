import Foundation
import RectoCore

enum BookDescriptionLookupResult: Equatable {
    case found(String)
    case notFound
}

enum BookDescriptionLookupError: Error, Equatable {
    case invalidQuery
    case offline
    case timedOut
    case busy
    case unavailable
    case invalidResponse

    var userMessage: String {
        switch self {
        case .invalidQuery:
            return "This book doesn’t have enough title metadata to look up."
        case .offline:
            return "Couldn’t reach Open Library. Check your connection."
        case .timedOut:
            return "Open Library took too long to respond."
        case .busy:
            return "Open Library is busy. Try again in a moment."
        case .unavailable:
            return "Open Library is unavailable right now."
        case .invalidResponse:
            return "Open Library returned an unexpected response."
        }
    }
}

/// On-demand description lookup against Open Library's free, keyless API.
/// This is the app's only network path and runs solely after the reader taps
/// "Look up on Open Library" for a book with no description.
struct BookDescriptionLookupService: Sendable {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func lookup(title: String, authors: String) async throws -> BookDescriptionLookupResult {
        guard let searchURL = BookDescriptionLookup.searchURL(title: title) else {
            throw BookDescriptionLookupError.invalidQuery
        }
        guard let searchData = try await fetch(searchURL) else {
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

        guard let workData = try await fetch(workURL) else {
            return .notFound
        }
        guard let description = BookDescriptionLookup.parseWorkDescription(workData) else {
            return .notFound
        }
        return .found(description)
    }

    /// Returns `nil` for a 404 so a missing remote work reads as "not found"
    /// rather than a connection failure.
    private func fetch(_ url: URL) async throws -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Recto/1.0 (iOS; local-first EPUB reader)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw BookDescriptionLookupError.invalidResponse
            }
            switch http.statusCode {
            case 200...299:
                return data
            case 404:
                return nil
            case 429:
                throw BookDescriptionLookupError.busy
            case 500...599:
                throw BookDescriptionLookupError.unavailable
            default:
                throw BookDescriptionLookupError.invalidResponse
            }
        } catch let error as BookDescriptionLookupError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                throw CancellationError()
            case .timedOut:
                throw BookDescriptionLookupError.timedOut
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
                 .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff,
                 .dataNotAllowed, .secureConnectionFailed:
                throw BookDescriptionLookupError.offline
            default:
                throw BookDescriptionLookupError.offline
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw BookDescriptionLookupError.invalidResponse
        }
    }
}
