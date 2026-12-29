import Foundation
import Testing
@testable import RectoCore

@Suite("Smart shelf presets")
struct SmartShelfTests {
    private func samplePreset() -> SmartShelfPreset {
        SmartShelfPreset(
            id: "preset-1",
            name: "Five Star Reading",
            filter: .reading,
            collectionFilterID: "collection-1",
            ratingFilter: .five,
            completionFilter: .thisYear,
            reviewFilter: .hasReview,
            sort: .rating,
            ascending: true
        )
    }

    @Test("Preset round-trips through Codable")
    func codableRoundTrip() throws {
        let preset = samplePreset()
        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(SmartShelfPreset.self, from: data)
        #expect(decoded == preset)
        #expect(decoded.id == "preset-1")
        #expect(decoded.name == "Five Star Reading")
        #expect(decoded.filter == .reading)
        #expect(decoded.collectionFilterID == "collection-1")
        #expect(decoded.ratingFilter == .five)
        #expect(decoded.completionFilter == .thisYear)
        #expect(decoded.reviewFilter == .hasReview)
        #expect(decoded.sort == .rating)
        #expect(decoded.ascending == true)
    }

    @Test("Save and load persist presets in isolated UserDefaults")
    func saveAndLoad() throws {
        let suite = "recto.tests.smartShelves.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SmartShelfStore(defaults: defaults)
        #expect(store.load().isEmpty)

        let presets = [
            samplePreset(),
            SmartShelfPreset(
                id: "preset-2",
                name: "Up Next",
                filter: .unread,
                completionFilter: .missing,
                reviewFilter: .noReview,
                sort: .dateAdded,
                ascending: false
            ),
        ]
        store.save(presets)
        #expect(store.load() == presets)
        #expect(store.load().map(\.id) == ["preset-1", "preset-2"])
    }

    @Test("Corrupt or invalid payloads load as an empty list")
    func corruptPayloadReturnsEmpty() throws {
        let suite = "recto.tests.smartShelves.corrupt.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SmartShelfStore(defaults: defaults)
        defaults.set(Data("not json".utf8), forKey: SmartShelfStore.storageKey)
        #expect(store.load().isEmpty)

        defaults.set(Data("{\"name\":\"wrong shape\"}".utf8), forKey: SmartShelfStore.storageKey)
        #expect(store.load().isEmpty)

        let invalidFilter = """
        [{"id":"p","name":"Bad","filter":"nope","ratingFilter":"any","completionFilter":"any","reviewFilter":"any","sort":"title","ascending":true}]
        """
        defaults.set(Data(invalidFilter.utf8), forKey: SmartShelfStore.storageKey)
        #expect(store.load().isEmpty)
    }

    @Test("Matches compares all filter and sort fields")
    func matchesComparesAllFields() {
        let preset = samplePreset()

        #expect(
            preset.matches(
                filter: .reading,
                collectionFilterID: "collection-1",
                ratingFilter: .five,
                completionFilter: .thisYear,
                reviewFilter: .hasReview,
                sort: .rating,
                ascending: true
            )
        )
        #expect(
            !preset.matches(
                filter: .all,
                collectionFilterID: "collection-1",
                ratingFilter: .five,
                completionFilter: .thisYear,
                reviewFilter: .hasReview,
                sort: .rating,
                ascending: true
            )
        )
        #expect(
            !preset.matches(
                filter: .reading,
                collectionFilterID: nil,
                ratingFilter: .five,
                completionFilter: .thisYear,
                reviewFilter: .hasReview,
                sort: .rating,
                ascending: true
            )
        )
        #expect(
            !preset.matches(
                filter: .reading,
                collectionFilterID: "collection-1",
                ratingFilter: .fourPlus,
                completionFilter: .thisYear,
                reviewFilter: .hasReview,
                sort: .rating,
                ascending: true
            )
        )
        #expect(
            !preset.matches(
                filter: .reading,
                collectionFilterID: "collection-1",
                ratingFilter: .five,
                completionFilter: .any,
                reviewFilter: .hasReview,
                sort: .rating,
                ascending: true
            )
        )
        #expect(
            !preset.matches(
                filter: .reading,
                collectionFilterID: "collection-1",
                ratingFilter: .five,
                completionFilter: .thisYear,
                reviewFilter: .any,
                sort: .rating,
                ascending: true
            )
        )
        #expect(
            !preset.matches(
                filter: .reading,
                collectionFilterID: "collection-1",
                ratingFilter: .five,
                completionFilter: .thisYear,
                reviewFilter: .hasReview,
                sort: .title,
                ascending: true
            )
        )
        #expect(
            !preset.matches(
                filter: .reading,
                collectionFilterID: "collection-1",
                ratingFilter: .five,
                completionFilter: .thisYear,
                reviewFilter: .hasReview,
                sort: .rating,
                ascending: false
            )
        )
    }
}
