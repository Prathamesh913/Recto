import Foundation
import UIKit
import RectoCore

/// Bounded concurrency gate for Open Library cover requests so scrolling a
/// large Reading List never floods the free API.
actor CoverFetchLimiter {
    static let shared = CoverFetchLimiter(limit: 3)

    private let limit: Int
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.limit = max(1, limit)
    }

    func acquire() async {
        if active < limit {
            active += 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if waiters.isEmpty {
            active = max(0, active - 1)
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }
}

/// Fetches a cover from Open Library's free keyless Covers API after matching
/// a work by title + author with the same conservative matcher used for
/// descriptions. Returns JPEG data ready for `BookFileStore.saveCoverData`.
struct BookCoverLookupService: Sendable {
    private let session: URLSession
    private let limiter: CoverFetchLimiter

    init(session: URLSession = .shared, limiter: CoverFetchLimiter = .shared) {
        self.session = session
        self.limiter = limiter
    }

    func coverData(title: String, authors: String, isbn: String? = nil) async -> Data? {
        await limiter.acquire()
        let data: Data?
        if Task.isCancelled {
            data = nil
        } else {
            data = await fetchCoverData(title: title, authors: authors, isbn: isbn)
        }
        await limiter.release()
        return data
    }

    private func fetchCoverData(title: String, authors: String, isbn: String?) async -> Data? {
        // Direct ISBN covers avoid a title-search round trip and identify the
        // exact edition imported from Goodreads.
        if let isbn,
           let directURL = BookDescriptionLookup.coverURL(forISBN: isbn),
           let directData = await fetch(directURL, accept: "image/jpeg"),
           let jpeg = encodedCover(directData) {
            return jpeg
        }

        guard let searchURL = BookDescriptionLookup.searchURL(title: title) else {
            return nil
        }
        guard let searchData = await fetch(searchURL, accept: "application/json") else {
            return nil
        }
        let candidates = BookDescriptionLookup.parseSearchResponse(searchData)
        guard let candidate = BookDescriptionLookup.bestCandidate(
            title: title,
            authors: authors,
            candidates: candidates
        ),
              let coverID = candidate.coverID,
              let coverURL = BookDescriptionLookup.coverURL(forID: coverID)
        else {
            return nil
        }
        guard let imageData = await fetch(coverURL, accept: "image/jpeg") else {
            return nil
        }
        return encodedCover(imageData)
    }

    private func encodedCover(_ imageData: Data) -> Data? {
        guard let image = UIImage(data: imageData) else { return nil }
        return image.jpegData(compressionQuality: 0.86)
    }

    private func fetch(_ url: URL, accept: String) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("Recto/1.0 (iOS; local-first EPUB reader)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty
            else { return nil }
            return data
        } catch {
            return nil
        }
    }
}
