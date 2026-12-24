import Foundation
import Testing
@testable import RectoCore

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }
}

@Suite("Book dice roll")
struct BookDiceRollTests {
    private func book(
        _ id: String,
        status: BookStatus,
        placeholder: Bool = false
    ) -> Book {
        Book(
            id: id,
            contentHash: "hash-\(id)",
            filePath: placeholder ? "" : "Books/\(id)/book.epub",
            fileSizeBytes: placeholder ? 0 : 1_000,
            title: "Book \(id)",
            authors: "Author",
            status: status,
            isPlaceholder: placeholder
        )
    }

    @Test("Plan lands on an unread book and never reveals it before the final step")
    func planEndsOnUnreadBook() throws {
        var generator = SeededGenerator(seed: 42)
        let books = [
            book("u1", status: .unread),
            book("r1", status: .reading),
            book("f1", status: .finished),
            book("u2", status: .unread),
            book("f2", status: .finished),
            book("p1", status: .unread, placeholder: true),
        ]
        let plan = try #require(
            BookDiceRollPlanner.plan(books: books, stepCount: 13, using: &generator)
        )

        #expect(plan.steps.count == 13)
        #expect(plan.steps.last == plan.targetID)
        let target = try #require(books.first { $0.id == plan.targetID })
        #expect(target.status == .unread)
        #expect(!target.isPlaceholderEntry)
        #expect(!plan.steps.dropLast().contains(plan.targetID))
        #expect(plan.steps.allSatisfy { id in books.contains { $0.id == id && !$0.isPlaceholderEntry } })
        #expect(!plan.steps.contains("p1"))

        for pair in zip(plan.steps, plan.steps.dropFirst()) {
            #expect(pair.0 != pair.1)
        }
    }

    @Test("A full-length roll visits every library book once and ends on the unread pick")
    func fullLengthPlanCoversLibrary() throws {
        var generator = SeededGenerator(seed: 7)
        let books = [
            book("a", status: .finished),
            book("b", status: .reading),
            book("c", status: .unread),
            book("d", status: .finished),
        ]
        let plan = try #require(
            BookDiceRollPlanner.plan(books: books, stepCount: books.count, using: &generator)
        )
        #expect(plan.steps.count == books.count)
        #expect(Set(plan.steps) == Set(books.map(\.id)))
        #expect(plan.steps.last == "c")
        #expect(plan.targetID == "c")
    }

    @Test("Plans default to a bounded length and return nil without unread books")
    func planBoundsAndEligibility() throws {
        var generator = SeededGenerator(seed: 99)
        let largeLibrary = (0..<40).map { index in
            book("b\(index)", status: index % 3 == 0 ? .unread : .finished)
        }
        let largePlan = try #require(
            BookDiceRollPlanner.plan(books: largeLibrary, using: &generator)
        )
        #expect(largePlan.steps.count == BookDiceRollPlanner.maximumStepCount)

        let smallLibrary = (0..<4).map { index in
            book("s\(index)", status: index == 2 ? .unread : .finished)
        }
        let smallPlan = try #require(
            BookDiceRollPlanner.plan(books: smallLibrary, using: &generator)
        )
        #expect(smallPlan.steps.count == BookDiceRollPlanner.minimumStepCount)
        #expect(smallPlan.targetID == "s2")

        #expect(
            BookDiceRollPlanner.plan(
                books: [book("done", status: .finished), book("reading", status: .reading)],
                using: &generator
            ) == nil
        )
        #expect(
            BookDiceRollPlanner.plan(
                books: [book("missing", status: .unread, placeholder: true)],
                using: &generator
            ) == nil
        )
    }

    @Test("Tiny libraries avoid stuttering on the only other book")
    func tinyLibraryPlan() throws {
        var generator = SeededGenerator(seed: 11)
        let onlyTarget = try #require(
            BookDiceRollPlanner.plan(
                books: [book("only", status: .unread)],
                using: &generator
            )
        )
        #expect(onlyTarget.steps == ["only"])
        #expect(onlyTarget.targetID == "only")

        let pair = [book("target", status: .unread), book("other", status: .finished)]
        let pairPlan = try #require(
            BookDiceRollPlanner.plan(books: pair, stepCount: 10, using: &generator)
        )
        #expect(pairPlan.steps == ["other", "target"])
        #expect(pairPlan.targetID == "target")
    }

    @Test("Step delays accelerate out into a slower finale within bounds")
    func timingCurve() {
        let count = 12
        let delays = (0..<count).map {
            BookDiceRollTiming.stepDelay(afterStep: $0, totalSteps: count)
        }
        #expect(delays == delays.sorted())
        #expect(delays.first == BookDiceRollTiming.minimumStepDelay)
        #expect(abs(delays.last! - BookDiceRollTiming.maximumStepDelay) < 0.000_001)
        #expect(BookDiceRollTiming.stepDelay(afterStep: 0, totalSteps: 1) == BookDiceRollTiming.maximumStepDelay)
        #expect(BookDiceRollTiming.stepDelay(afterStep: -5, totalSteps: count) >= BookDiceRollTiming.minimumStepDelay)
        #expect(BookDiceRollTiming.stepDelay(afterStep: 99, totalSteps: count) <= BookDiceRollTiming.maximumStepDelay)
    }
}
