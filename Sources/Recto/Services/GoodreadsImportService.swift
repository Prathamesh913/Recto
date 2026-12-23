import Foundation
import RectoCore
import RectoData

struct GoodreadsImportOutcome: Sendable {
    let totalRecords: Int
    let matchedBooks: Int
    let updatedBooks: Int
    let unmatchedRecords: Int
    let ambiguousRecords: Int
    let tagsAdded: Int
    let placeholdersAdded: Int
    let placeholdersUpdated: Int
    let unmatchedTitles: [String]
    let ambiguousTitles: [String]
}

enum GoodreadsImportError: LocalizedError {
    case unreadableFile(String)
    case saveFailed

    var errorDescription: String? {
        switch self {
        case let .unreadableFile(name):
            return "Couldn’t read \(name). Make sure the Goodreads CSV is downloaded and try again."
        case .saveFailed:
            return "Recto couldn’t save the imported reading history to your library."
        }
    }
}

/// Applies a Goodreads library export CSV to books that already exist in the
/// local library. Matching is read-only against the EPUBs and skips books not
/// present locally or ambiguous duplicates; unmatched rows never create fake
/// books without an EPUB file.
@MainActor
final class GoodreadsImportService {
    private let container: AppContainer

    init(container: AppContainer) {
        self.container = container
    }

    func importHistory(from url: URL) async throws -> GoodreadsImportOutcome {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw GoodreadsImportError.unreadableFile(url.lastPathComponent)
        }
        guard let text = decodeCSV(data) else {
            throw GoodreadsImportError.unreadableFile(url.lastPathComponent)
        }

        let records = try GoodreadsHistoryParser.parse(csv: text)
        guard !records.isEmpty else {
            return GoodreadsImportOutcome(
                totalRecords: 0,
                matchedBooks: 0,
                updatedBooks: 0,
                unmatchedRecords: 0,
                ambiguousRecords: 0,
                tagsAdded: 0,
                placeholdersAdded: 0,
                placeholdersUpdated: 0,
                unmatchedTitles: [],
                ambiguousTitles: []
            )
        }

        let repo = container.bookRepo
        let books: [Book]
        do {
            books = try await repo.allBooksIncludingPlaceholders()
        } catch {
            throw GoodreadsImportError.saveFailed
        }
        let plan = GoodreadsHistoryPlanner.plan(records: records, books: books)
        let booksByID = Dictionary(uniqueKeysWithValues: books.map { ($0.id, $0) })
        let now = nowMs()

        var updatedBooks = 0
        var tagsAdded = 0
        var placeholdersAdded = 0
        var placeholdersUpdated = 0
        do {
            for (index, update) in plan.updates.enumerated() {
                guard let original = booksByID[update.bookID] else { continue }
                var changed = false
                if update.hasChanges(comparedTo: original) {
                    let updated = update.applying(to: original, updatedAtMs: now + Int64(index))
                    try await repo.saveBook(updated)
                    changed = true
                }
                if !update.shelves.isEmpty {
                    let existingTags = try await repo.tags(forBookID: original.id).map(\.name)
                    let existingKeys = Set(existingTags.map { $0.lowercased() })
                    let additions = update.shelves.filter { !existingKeys.contains($0.lowercased()) }
                    if !additions.isEmpty {
                        _ = try await repo.setTags(bookID: original.id, names: existingTags + additions)
                        tagsAdded += additions.count
                        changed = true
                    }
                }
                if changed {
                    updatedBooks += 1
                }
            }

            // If a real matching book now exists, drop stale want-to-read
            // placeholders for the same Goodreads title/author.
            for hash in plan.matchedPlaceholderHashes {
                if let existing = try? await repo.book(contentHash: hash), existing.isPlaceholderEntry {
                    _ = try await repo.deleteBook(id: existing.id)
                    container.fileStore.deleteBookFiles(hash: existing.contentHash)
                }
            }

            // Preserve unmatched Goodreads to-read rows as metadata-only
            // want-to-read placeholders that can later receive an EPUB.
            let toReadRows = plan.unmatched.filter { $0.status == .unread }
            for (index, record) in toReadRows.enumerated() {
                let hash = GoodreadsPlaceholder.contentHash(for: record)
                let existing = try? await repo.book(contentHash: hash)
                if let existing, !existing.isPlaceholderEntry { continue }
                guard let placeholder = GoodreadsPlaceholder.makeBook(
                    for: record,
                    existing: existing,
                    nowMs: now + Int64(1000 + index)
                ) else { continue }
                try await repo.saveBook(placeholder)
                if existing == nil {
                    placeholdersAdded += 1
                } else {
                    placeholdersUpdated += 1
                }
                if !record.shelves.isEmpty {
                    let existingTags = try await repo.tags(forBookID: placeholder.id).map(\.name)
                    let existingKeys = Set(existingTags.map { $0.lowercased() })
                    let additions = record.shelves.filter { !existingKeys.contains($0.lowercased()) }
                    if !additions.isEmpty {
                        _ = try await repo.setTags(bookID: placeholder.id, names: existingTags + additions)
                        tagsAdded += additions.count
                    }
                }
            }
        } catch {
            throw GoodreadsImportError.saveFailed
        }

        return GoodreadsImportOutcome(
            totalRecords: records.count,
            matchedBooks: plan.updates.count,
            updatedBooks: updatedBooks,
            unmatchedRecords: plan.unmatched.count,
            ambiguousRecords: plan.ambiguous.count,
            tagsAdded: tagsAdded,
            placeholdersAdded: placeholdersAdded,
            placeholdersUpdated: placeholdersUpdated,
            unmatchedTitles: plan.unmatched.map(\.title),
            ambiguousTitles: plan.ambiguous.map(\.record.title)
        )
    }

    private func decodeCSV(_ data: Data) -> String? {
        if let value = String(data: data, encoding: .utf8) {
            return value
        }
        if let value = String(data: data, encoding: .utf16) {
            return value
        }
        if let value = String(data: data, encoding: .isoLatin1) {
            return value
        }
        return nil
    }
}
