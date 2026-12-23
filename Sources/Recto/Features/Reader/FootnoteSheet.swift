import SwiftUI
import UIKit
import RectoCore

struct FootnoteSheet: View {
    @Environment(\.dismiss) private var dismiss

    let payload: FootnotePayload
    let onJumpToEndnotes: () -> Void

    private var plainText: String {
        FootnoteTextConverter.plainText(from: payload.content)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Footnote",
                subtitle: payload.chapterTitle,
                onClose: { dismiss() }
            )
            ScrollView {
                Text(plainText.isEmpty ? "Footnote content is unavailable in this book." : plainText)
                    .font(.body)
                    .foregroundStyle(RectoColors.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, RectoSpacing.lg)
                    .padding(.vertical, RectoSpacing.sm)
                    .textSelection(.enabled)
            }
            VStack(spacing: RectoSpacing.xs) {
                HairlineDivider()
                HStack(spacing: RectoSpacing.sm) {
                    Button("Close") { dismiss() }
                        .buttonStyle(RectoSecondaryButtonStyle())
                        .frame(maxWidth: .infinity)
                    Button("Jump to Endnotes") {
                        onJumpToEndnotes()
                        dismiss()
                    }
                    .buttonStyle(RectoPrimaryButtonStyle())
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.top, RectoSpacing.sm)
                .padding(.bottom, RectoSpacing.md)
            }
            .background(RectoColors.bgElevated)
        }
        .background(RectoColors.bgElevated.ignoresSafeArea())
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

enum FootnoteTextConverter {
    @MainActor
    static func plainText(from html: String) -> String {
        let wrapped = "<html><body>\(html)</body></html>"
        if let data = wrapped.data(using: .utf8),
           let attributed = try? NSAttributedString(
               data: data,
               options: [
                   .documentType: NSAttributedString.DocumentType.html,
                   .characterEncoding: String.Encoding.utf8.rawValue,
               ],
               documentAttributes: nil
           ) {
            return normalize(attributed.string)
        }
        return normalize(stripTags(html))
    }

    private static func normalize(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripTags(_ html: String) -> String {
        let withBreaks = html
            .replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "(?i)</p\\s*>", with: "\n", options: .regularExpression)
        let stripped = withBreaks.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = [
            "&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
        ]
        var result = stripped
        for (entity, replacement) in entities {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return result
    }
}
