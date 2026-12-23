import SwiftUI
import RectoCore

struct ReaderOverlayStyle {
    let theme: ReadingThemeSpec

    var surface: Color { theme.isDark ? Color(hex: "#262523") : Color(hex: "#FFFFFF") }
    var ink: Color { theme.isDark ? Color(hex: "#F2EFE9") : Color(hex: "#181715") }
    var secondary: Color { theme.isDark ? Color(hex: "#9E9A90") : Color(hex: "#636059") }
    var hairline: Color { ink.opacity(0.10) }
    var accent: Color { Color(hex: theme.linkHex) }
    var destructive: Color { theme.isDark ? Color(hex: "#E55353") : Color(hex: "#B82E2E") }

    var shadow: Color { Color.black.opacity(theme.isDark ? 0.42 : 0.16) }
}

private func floatingCardPosition(anchor: CGRect, cardSize: CGSize, container: CGSize) -> CGPoint {
    let effectiveAnchor: CGRect
    if anchor.isNull || anchor.isEmpty || anchor.width <= 1 || anchor.height <= 1 {
        effectiveAnchor = CGRect(x: container.width / 2, y: container.height * 0.6, width: 0, height: 0)
    } else {
        effectiveAnchor = anchor
    }
    let halfWidth = cardSize.width / 2
    let halfHeight = cardSize.height / 2
    let maxX = max(container.width - halfWidth - 8, halfWidth + 8)
    let x = min(max(effectiveAnchor.midX, halfWidth + 8), maxX)
    var y = effectiveAnchor.minY - halfHeight - 12
    if y < halfHeight + 12 {
        y = effectiveAnchor.maxY + halfHeight + 12
    }
    let maxY = max(container.height - halfHeight - 12, halfHeight + 12)
    y = min(max(y, halfHeight + 12), maxY)
    return CGPoint(x: x, y: y)
}

// MARK: - Text selection menu

struct SelectionOverlayView: View {
    let model: ReaderViewModel
    let draft: SelectionDraft
    let containerSize: CGSize
    let onReturnToReading: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focusedColorKey: HighlightColorKey?

    private var style: ReaderOverlayStyle {
        ReaderOverlayStyle(theme: model.themeSpec)
    }

    private var cardSize: CGSize {
        CGSize(width: 361, height: 52)
    }

    var body: some View {
        let position = floatingCardPosition(anchor: draft.frame, cardSize: cardSize, container: containerSize)
        HStack(spacing: 0) {
            ForEach(HighlightColorKey.allCases) { key in
                let spec = RectoHighlightSpecs.spec(for: key)
                Button {
                    Task { @MainActor in
                        _ = await model.commitSelection(color: key, style: model.selectedStyle)
                        onReturnToReading()
                    }
                } label: {
                    Circle()
                        .fill(spec.swatchColor)
                        .frame(width: 22, height: 22)
                        .overlay(Circle().stroke(Color.black.opacity(0.15), lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel("Highlight \(spec.label)")
                .accessibilityFocused($focusedColorKey, equals: key)
            }

            Rectangle()
                .fill(style.hairline)
                .frame(width: 1, height: 24)

            Button {
                model.selectedStyle = model.selectedStyle == .underline ? .highlight : .underline
            } label: {
                Image(systemName: "underline")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(model.selectedStyle == .underline ? style.accent : style.ink)
                    .frame(width: 44, height: 44)
                    .background(
                        model.selectedStyle == .underline ? style.accent.opacity(0.15) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel("Underline style")
            .accessibilityAddTraits(model.selectedStyle == .underline ? .isSelected : [])

            Button {
                model.startNoteFromSelection()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(style.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel("Add note")

            Button {
                model.copySelection()
                onReturnToReading()
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(style.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel("Copy passage")

            Button {
                model.defineSelection()
                onReturnToReading()
            } label: {
                Image(systemName: "character.book.closed")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(style.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel("Define")
        }
        .padding(.horizontal, 4)
        .frame(width: cardSize.width, height: cardSize.height)
        .background(style.surface)
        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                .strokeBorder(style.hairline, lineWidth: 0.5)
        )
        .shadow(color: style.shadow, radius: 12, y: 4)
        .position(position)
        .onAppear {
            DispatchQueue.main.async {
                if focusedColorKey == nil {
                    focusedColorKey = HighlightColorKey.allCases.first
                }
            }
        }
    }
}

// MARK: - Existing highlight edit popover

struct HighlightEditOverlayView: View {
    let model: ReaderViewModel
    let annotation: Annotation
    let frame: CGRect
    let containerSize: CGSize
    let onReturnToReading: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focusedColorKey: HighlightColorKey?

    private var style: ReaderOverlayStyle {
        ReaderOverlayStyle(theme: model.themeSpec)
    }

    private var cardSize: CGSize {
        CGSize(width: 321, height: 52)
    }

    var body: some View {
        let position = floatingCardPosition(anchor: frame, cardSize: cardSize, container: containerSize)
        HStack(spacing: 0) {
            ForEach(HighlightColorKey.allCases) { key in
                let spec = RectoHighlightSpecs.spec(for: key)
                let selected = annotation.colorKey == key
                Button {
                    model.updateAnnotationColor(annotationID: annotation.id, color: key)
                } label: {
                    Circle()
                        .fill(spec.swatchColor)
                        .frame(width: 22, height: 22)
                        .overlay(
                            Circle()
                                .stroke(selected ? style.ink : Color.black.opacity(0.15), lineWidth: selected ? 2 : 0.5)
                        )
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel("Change highlight to \(spec.label)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityFocused($focusedColorKey, equals: key)
            }

            Rectangle()
                .fill(style.hairline)
                .frame(width: 1, height: 24)

            Button {
                model.editNote(for: annotation)
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "note.text")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(style.ink)
                        .frame(width: 44, height: 44)
                    if annotation.hasNote {
                        Circle()
                            .fill(style.accent)
                            .frame(width: 6, height: 6)
                            .padding(.top, 13)
                            .padding(.trailing, 12)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel(annotation.hasNote ? "Edit note" : "Add note")

            Button {
                model.copyPassage(for: annotation)
                model.activeHighlightID = nil
                model.activeHighlightFrame = nil
                onReturnToReading()
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(style.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel("Copy passage")

            Button {
                model.deleteAnnotation(id: annotation.id)
                onReturnToReading()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(style.destructive)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel("Delete highlight")
        }
        .padding(.horizontal, 6)
        .frame(width: cardSize.width, height: cardSize.height)
        .background(style.surface)
        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                .strokeBorder(style.hairline, lineWidth: 0.5)
        )
        .shadow(color: style.shadow, radius: 12, y: 4)
        .position(position)
        .onAppear {
            DispatchQueue.main.async {
                if focusedColorKey == nil {
                    focusedColorKey = annotation.colorKey
                }
            }
        }
    }
}
