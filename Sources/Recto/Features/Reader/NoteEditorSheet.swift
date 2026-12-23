import SwiftUI
import RectoCore

struct NoteEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let annotation: Annotation
    let onSave: (String) -> Void

    @State private var noteText: String
    @FocusState private var editorFocused: Bool

    init(annotation: Annotation, onSave: @escaping (String) -> Void) {
        self.annotation = annotation
        self.onSave = onSave
        _noteText = State(initialValue: annotation.noteBody ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                    .font(.body)
                    .foregroundStyle(RectoColors.textSecondary)
                    .frame(minWidth: 60, minHeight: 44, alignment: .leading)
                Spacer()
                Text(annotation.hasNote ? "Edit Note" : "Add Note")
                    .font(.headline)
                    .foregroundStyle(RectoColors.textPrimary)
                Spacer()
                Button("Save") {
                    onSave(noteText)
                    dismiss()
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(RectoColors.accent)
                .frame(minWidth: 60, minHeight: 44, alignment: .trailing)
            }
            .padding(.horizontal, RectoSpacing.md)
            .padding(.top, RectoSpacing.xs)
            HairlineDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: RectoSpacing.md) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(RectoHighlightSpecs.spec(for: annotation.colorKey).swatchColor)
                                .frame(width: 8, height: 8)
                            Text(annotation.chapterTitle ?? "Passage")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(RectoColors.textSecondary)
                                .lineLimit(1)
                            Spacer()
                            Text(RectoFormatting.percent(annotation.totalProgression))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(RectoColors.textSecondary)
                        }
                        Text(annotation.quoteExact)
                            .font(.subheadline)
                            .foregroundStyle(RectoColors.textPrimary)
                            .lineLimit(6)
                            .padding(RectoSpacing.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RectoColors.bgSubtle)
                            .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: RectoSpacing.xs) {
                        SectionLabel(title: "Note")
                        ZStack(alignment: .topLeading) {
                            if noteText.isEmpty {
                                Text("Write a note…")
                                    .font(.body)
                                    .foregroundStyle(RectoColors.textSecondary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $noteText)
                                .focused($editorFocused)
                                .frame(minHeight: 160)
                                .scrollContentBackground(.hidden)
                                .background(Color.clear)
                        }
                        .padding(8)
                        .background(RectoColors.bgSubtle)
                        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
                    }
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.vertical, RectoSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(RectoColors.bgElevated.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            editorFocused = true
        }
    }
}
