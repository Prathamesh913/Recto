import SwiftUI
import RectoCore

struct ScrubberView: View {
    let progress: Double
    let chapterMarks: [Double]
    let accent: Color
    let track: Color
    let onSeek: (Double) -> Void
    let onCycleFooter: (() -> Void)?

    @State private var dragFraction: Double?
    @GestureState private var isTouching = false

    private let horizontalInset: CGFloat = 9
    private let thumbSize: CGFloat = 15

    var body: some View {
        GeometryReader { proxy in
            let usableWidth = max(proxy.size.width - horizontalInset * 2, 1)
            let activeFraction = min(max(dragFraction ?? progress, 0), 1)
            let thumbX = horizontalInset + usableWidth * CGFloat(activeFraction)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(track)
                    .frame(height: 3)
                    .padding(.horizontal, horizontalInset)

                Capsule()
                    .fill(accent)
                    .frame(width: usableWidth * CGFloat(activeFraction), height: 3)
                    .offset(x: horizontalInset)

                ForEach(Array(chapterMarks.enumerated()), id: \.offset) { _, mark in
                    if mark > 0.001 && mark < 0.999 {
                        Rectangle()
                            .fill(track.opacity(0.9))
                            .frame(width: 1, height: 8)
                            .offset(x: horizontalInset + usableWidth * CGFloat(mark) - 0.5)
                    }
                }

                Circle()
                    .fill(accent)
                    .frame(width: thumbSize, height: thumbSize)
                    .position(x: thumbX, y: proxy.size.height / 2)
            }
            .frame(height: 44)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouching) { _, touching, _ in
                        touching = true
                    }
                    .onChanged { value in
                        dragFraction = fraction(
                            atX: value.location.x,
                            inset: horizontalInset,
                            usableWidth: usableWidth
                        )
                    }
                    .onEnded { value in
                        let committed = dragFraction ?? fraction(
                            atX: value.location.x,
                            inset: horizontalInset,
                            usableWidth: usableWidth
                        )
                        dragFraction = nil
                        onSeek(committed)
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Reading progress")
            .accessibilityValue(RectoFormatting.percent(activeFraction))
            .accessibilityHint("Swipe up or down to move through the book")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    onSeek(min(progress + 0.05, 1))
                case .decrement:
                    onSeek(max(progress - 0.05, 0))
                @unknown default:
                    break
                }
            }
        }
        .frame(height: 44)
        .onChange(of: isTouching) { _, touching in
            guard !touching else { return }
            if dragFraction != nil {
                dragFraction = nil
            }
        }
    }

    private func fraction(atX x: CGFloat, inset: CGFloat, usableWidth: CGFloat) -> Double {
        let raw = Double((x - inset) / usableWidth)
        return min(max(raw, 0), 1)
    }
}
