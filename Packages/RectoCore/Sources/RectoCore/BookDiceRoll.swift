import Foundation

public struct BookDiceRollPlan: Equatable, Sendable {
    /// Ordered book IDs shown in the scrubber preview, ending with the winner.
    public let steps: [String]
    public let targetID: String

    public init(steps: [String], targetID: String) {
        self.steps = steps
        self.targetID = targetID
    }
}

public enum BookDiceRollTiming {
    public static let minimumStepDelay: TimeInterval = 0.055
    public static let maximumStepDelay: TimeInterval = 0.16
    public static let stepDelayExponent: Double = 3.0

    /// Rapid early ticks that ease into a slower finale, never exceeding the
    /// bounds so the roll stays short enough to feel playful, not tedious.
    public static func stepDelay(afterStep index: Int, totalSteps: Int) -> TimeInterval {
        guard totalSteps > 1 else { return maximumStepDelay }
        let clampedIndex = min(max(index, 0), totalSteps - 1)
        let progress = Double(clampedIndex) / Double(totalSteps - 1)
        return minimumStepDelay
            + (maximumStepDelay - minimumStepDelay) * pow(progress, stepDelayExponent)
    }
}

public enum BookDiceRollPlanner {
    public static let minimumStepCount = 10
    public static let maximumStepCount = 28

    /// Plans a random walk across the library that ends on an unread book.
    /// The winner never appears before the final step, and consecutive previews
    /// do not repeat unless the library has too few other books.
    public static func plan<G: RandomNumberGenerator>(
        books: [Book],
        stepCount: Int? = nil,
        using generator: inout G
    ) -> BookDiceRollPlan? {
        let usable = books.filter { !$0.isPlaceholderEntry }
        let eligible = usable.filter { $0.status == .unread }
        guard !eligible.isEmpty else { return nil }

        let target = eligible[Int.random(in: 0..<eligible.count, using: &generator)]
        let targetID = target.id
        let totalSteps = max(
            1,
            stepCount ?? min(max(usable.count, minimumStepCount), maximumStepCount)
        )
        guard totalSteps > 1 else {
            return BookDiceRollPlan(steps: [targetID], targetID: targetID)
        }

        let candidates = usable.map(\.id).filter { $0 != targetID }
        guard !candidates.isEmpty else {
            return BookDiceRollPlan(steps: [targetID], targetID: targetID)
        }

        var steps: [String] = []
        steps.reserveCapacity(totalSteps)
        var previous: String?
        var cycle: [String] = []
        var cycleIndex = 0

        for _ in 0..<(totalSteps - 1) {
            if cycleIndex >= cycle.count {
                var next = candidates.shuffled(using: &generator)
                if candidates.count > 1, next.first == previous,
                   let swapIndex = next.indices.dropFirst().first(where: { next[$0] != previous }) {
                    next.swapAt(0, swapIndex)
                }
                cycle = next
                cycleIndex = 0
            }
            let nextID = cycle[cycleIndex]
            cycleIndex += 1
            guard nextID != previous else { continue }
            steps.append(nextID)
            previous = nextID
        }
        steps.append(targetID)
        return BookDiceRollPlan(steps: steps, targetID: targetID)
    }
}
