import SwiftUI
import ReadiumShared
import RectoCore

private struct SearchGroup: Identifiable {
    let id = UUID()
    let title: String
    var locators: [Locator]
}

struct SearchSheet: View {
    let publication: Publication
    let bookTitle: String
    let onSelect: (Locator) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var groups: [SearchGroup] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var errorMessage: String?
    @FocusState private var searchFocused: Bool

    private var resultCount: Int {
        groups.reduce(0) { $0 + $1.locators.count }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Search in Book", subtitle: bookTitle, onClose: { dismiss() })

            HStack(spacing: RectoSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(RectoColors.textSecondary)
                TextField("Search this book", text: $query)
                    .focused($searchFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button {
                        query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(RectoColors.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, query.isEmpty ? 12 : 0)
            .frame(minHeight: 44)
            .background(RectoColors.bgSubtle)
            .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
            .padding(.horizontal, RectoSpacing.lg)
            .padding(.bottom, RectoSpacing.sm)

            HairlineDivider()

            results
        }
        .background(RectoColors.bgElevated.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task {
            // Let the sheet finish presenting before asking for keyboard focus.
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            searchFocused = true
        }
        .task(id: query) {
            await performSearch()
        }
    }

    @ViewBuilder
    private var results: some View {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(spacing: RectoSpacing.xs) {
                Spacer()
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(RectoColors.textSecondary.opacity(0.7))
                Text("Type a word or phrase to search the full text.")
                    .font(.subheadline)
                    .foregroundStyle(RectoColors.textSecondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding(.horizontal, 32)
        } else if let errorMessage {
            VStack(spacing: RectoSpacing.sm) {
                Spacer()
                Text("Search could not run.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RectoColors.textPrimary)
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(RectoColors.textSecondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding(.horizontal, 32)
        } else if isSearching && groups.isEmpty {
            VStack(spacing: RectoSpacing.sm) {
                Spacer()
                ProgressView().tint(RectoColors.accent)
                Text("Searching…")
                    .font(.footnote)
                    .foregroundStyle(RectoColors.textSecondary)
                Spacer()
            }
        } else if hasSearched && groups.isEmpty {
            VStack(spacing: RectoSpacing.xs) {
                Spacer()
                Text("No matches.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RectoColors.textPrimary)
                Text("Try a different word or spelling.")
                    .font(.footnote)
                    .foregroundStyle(RectoColors.textSecondary)
                Spacer()
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    HStack {
                        Text(resultCount == 1 ? "1 match" : "\(resultCount) matches")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(RectoColors.textSecondary)
                        Spacer()
                        if isSearching {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    .padding(.horizontal, RectoSpacing.lg)
                    .padding(.vertical, RectoSpacing.xs)

                    ForEach(groups) { group in
                        Text(group.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RectoColors.textSecondary)
                            .padding(.horizontal, RectoSpacing.lg)
                            .padding(.top, RectoSpacing.sm)
                            .padding(.bottom, RectoSpacing.xxs)
                        ForEach(Array(group.locators.enumerated()), id: \.offset) { _, locator in
                            Button {
                                onSelect(locator)
                            } label: {
                                resultRow(locator)
                            }
                            .buttonStyle(.plain)
                            HairlineDivider()
                                .padding(.leading, RectoSpacing.lg)
                        }
                    }
                }
                .padding(.bottom, RectoSpacing.xl)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func resultRow(_ locator: Locator) -> some View {
        HStack(alignment: .top, spacing: RectoSpacing.sm) {
            Text(snippet(for: locator))
                .font(.subheadline)
                .foregroundStyle(RectoColors.textPrimary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Text(RectoFormatting.percent(locator.locations.totalProgression ?? 0))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(RectoColors.textSecondary)
        }
        .padding(.horizontal, RectoSpacing.lg)
        .padding(.vertical, RectoSpacing.sm)
        .frame(minHeight: 56, alignment: .topLeading)
        .contentShape(Rectangle())
    }

    private func snippet(for locator: Locator) -> AttributedString {
        var result = AttributedString()
        if let before = locator.text.before {
            result += AttributedString(before)
        }
        if let highlight = locator.text.highlight {
            var bold = AttributedString(highlight)
            bold.font = .body.bold()
            result += bold
        }
        if let after = locator.text.after {
            result += AttributedString(after)
        }
        if result.characters.isEmpty, let fallback = locator.title {
            result = AttributedString(fallback)
        }
        return result
    }

    @MainActor
    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            groups = []
            isSearching = false
            hasSearched = false
            errorMessage = nil
            return
        }
        do {
            try await Task.sleep(nanoseconds: 220_000_000)
        } catch {
            return
        }
        if Task.isCancelled { return }
        isSearching = true
        hasSearched = false
        errorMessage = nil

        let result = await publication.search(query: trimmed)
        switch result {
        case let .failure(error):
            errorMessage = message(for: error)
            isSearching = false
            hasSearched = true
            groups = []
        case let .success(iterator):
            var built: [SearchGroup] = []
            while !Task.isCancelled {
                let next = await iterator.next()
                switch next {
                case let .success(page?):
                    for locator in page.locators {
                        append(locator, to: &built)
                    }
                    groups = built
                    hasSearched = true
                case .success(nil):
                    groups = built
                    isSearching = false
                    hasSearched = true
                    return
                case let .failure(error):
                    errorMessage = message(for: error)
                    groups = built
                    isSearching = false
                    hasSearched = true
                    return
                }
            }
        }
    }

    private func append(_ locator: Locator, to groups: inout [SearchGroup]) {
        let rawTitle = locator.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = rawTitle.isEmpty ? "Section" : rawTitle
        if let lastIndex = groups.indices.last, groups[lastIndex].title == title {
            groups[lastIndex].locators.append(locator)
        } else {
            groups.append(SearchGroup(title: title, locators: [locator]))
        }
    }

    private func message(for error: SearchError) -> String {
        switch error {
        case .publicationNotSearchable:
            return "This book has no searchable text."
        case .badQuery:
            return "That search query could not be used."
        case .reading:
            return "A chapter could not be read while searching."
        }
    }
}
