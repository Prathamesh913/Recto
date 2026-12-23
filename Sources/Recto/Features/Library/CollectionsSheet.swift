import SwiftUI
import RectoCore
import RectoData

struct CollectionsSheet: View {
    enum OrganizerTab: String, CaseIterable, Identifiable {
        case collections
        case tags

        var id: String { rawValue }

        var label: String {
            switch self {
            case .collections: return "Collections"
            case .tags: return "Tags"
            }
        }
    }

    private enum RenameTarget {
        case collection(Collection)
        case tag(Tag)

        var currentName: String {
            switch self {
            case let .collection(collection): return collection.name
            case let .tag(tag): return tag.name
            }
        }
    }

    private enum DeleteTarget {
        case collection(Collection)
        case tag(Tag)

        var name: String {
            switch self {
            case let .collection(collection): return collection.name
            case let .tag(tag): return tag.name
            }
        }
    }

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    let selectedID: String?
    let onSelect: (String?) -> Void

    @State private var tab: OrganizerTab = .collections
    @State private var collections: [Collection] = []
    @State private var memberships: [String: Set<String>] = [:]
    @State private var tags: [Tag] = []
    @State private var tagUsage: [String: Int] = [:]
    @State private var totalBooks = 0
    @State private var newName = ""
    @State private var renameTarget: RenameTarget?
    @State private var renameText = ""
    @State private var deleteTarget: DeleteTarget?
    @State private var errorMessage: String?
    @State private var isWorking = false

    init(selectedID: String? = nil, onSelect: @escaping (String?) -> Void) {
        self.selectedID = selectedID
        self.onSelect = onSelect
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Collections & Tags",
                subtitle: "Organize books into collections and lightweight tags",
                onClose: { dismiss() }
            )
            Picker("Section", selection: $tab) {
                ForEach(OrganizerTab.allCases) { item in
                    Text(item.label).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, RectoSpacing.lg)
            .padding(.bottom, RectoSpacing.sm)

            HairlineDivider()

            ScrollView {
                VStack(spacing: 0) {
                    if tab == .collections {
                        collectionsList
                    } else {
                        tagsList
                    }
                }
                .padding(.top, RectoSpacing.xs)
            }

            VStack(spacing: RectoSpacing.xs) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(RectoColors.destructive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HairlineDivider()
                HStack(spacing: RectoSpacing.xs) {
                    TextField(tab == .collections ? "New collection" : "New tag", text: $newName)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit { createCurrent() }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(RectoColors.bgSubtle)
                        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
                    Button("Add") { createCurrent() }
                        .buttonStyle(RectoSecondaryButtonStyle())
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isWorking)
                        .opacity(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.vertical, RectoSpacing.sm)
            }
            .background(RectoColors.bgElevated)
        }
        .background(RectoColors.bgElevated.ignoresSafeArea())
        .task { await reload() }
        .onChange(of: tab) { _, _ in
            newName = ""
            errorMessage = nil
        }
        .onChange(of: errorMessage) { _, message in
            if let message { RectoAccessibility.announce(message) }
        }
        .alert(
            renameTarget == nil ? "Rename" : "Rename \(renameLabel)",
            isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            ),
            presenting: renameTarget
        ) { target in
            TextField("Name", text: $renameText)
            Button("Save") { rename(target) }
            Button("Cancel", role: .cancel) { renameTarget = nil }
        } message: { _ in
            Text("Choose a new name.")
        }
        .confirmationDialog(
            deleteTarget.map { "Delete \($0.name)?" } ?? "Delete item?",
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            ),
            presenting: deleteTarget
        ) { target in
            switch target {
            case let .collection(collection):
                Button("Delete Collection", role: .destructive) { delete(.collection(collection)) }
            case let .tag(tag):
                Button("Delete Tag", role: .destructive) { delete(.tag(tag)) }
            }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        } message: { target in
            switch target {
            case .collection:
                Text("Books stay in your library.")
            case .tag:
                Text("The tag is removed from every book.")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var renameLabel: String {
        switch renameTarget {
        case .collection: return "Collection"
        case .tag: return "Tag"
        case nil: return "Item"
        }
    }

    // MARK: Collections list

    @ViewBuilder
    private var collectionsList: some View {
        selectionRow(
            title: "All Books",
            count: totalBooks,
            isSelected: selectedID == nil,
            onSelect: {
                onSelect(nil)
                dismiss()
            }
        )
        HairlineDivider()

        if collections.isEmpty {
            emptyRow("No collections yet.")
        } else {
            ForEach(collections) { collection in
                collectionRow(collection)
                HairlineDivider()
            }
        }
    }

    private func selectionRow(title: String, count: Int, isSelected: Bool, onSelect: @escaping () -> Void) -> some View {
        Button(action: onSelect) {
            HStack(spacing: RectoSpacing.sm) {
                Image(systemName: "books.vertical")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(RectoColors.textSecondary)
                    .frame(width: 22)
                Text(title)
                    .font(.body)
                    .foregroundStyle(RectoColors.textPrimary)
                Spacer()
                Text("\(count)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(RectoColors.textSecondary)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RectoColors.accent)
                }
            }
            .padding(.horizontal, RectoSpacing.lg)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func collectionRow(_ collection: Collection) -> some View {
        HStack(spacing: 0) {
            Button {
                onSelect(collection.id)
                dismiss()
            } label: {
                HStack(spacing: RectoSpacing.sm) {
                    Image(systemName: "folder")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(RectoColors.textSecondary)
                        .frame(width: 22)
                    Text(collection.name)
                        .font(.body)
                        .foregroundStyle(RectoColors.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(collectionCount(collection))")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(RectoColors.textSecondary)
                    if selectedID == collection.id {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(RectoColors.accent)
                    }
                }
                .padding(.leading, RectoSpacing.lg)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    renameText = collection.name
                    renameTarget = .collection(collection)
                } label: {
                    Label("Rename", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    deleteTarget = .collection(collection)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(RectoColors.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Edit collection \(collection.name)")
            .padding(.trailing, RectoSpacing.xs)
        }
    }

    // MARK: Tags list

    @ViewBuilder
    private var tagsList: some View {
        if tags.isEmpty {
            emptyRow("No tags yet.")
        } else {
            ForEach(tags) { tag in
                HStack(spacing: 0) {
                    HStack(spacing: RectoSpacing.sm) {
                        Image(systemName: "tag")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(RectoColors.textSecondary)
                            .frame(width: 22)
                        Text(tag.name)
                            .font(.body)
                            .foregroundStyle(RectoColors.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(tagUsage[tag.id] ?? 0)")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(RectoColors.textSecondary)
                    }
                    .padding(.leading, RectoSpacing.lg)
                    .frame(minHeight: 48)

                    Menu {
                        Button {
                            renameText = tag.name
                            renameTarget = .tag(tag)
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            deleteTarget = .tag(tag)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(RectoColors.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Edit tag \(tag.name)")
                    .padding(.trailing, RectoSpacing.xs)
                }
                HairlineDivider()
            }
        }
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(RectoColors.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, RectoSpacing.lg)
            .padding(.vertical, RectoSpacing.md)
    }

    private func collectionCount(_ collection: Collection) -> Int {
        memberships.values.filter { $0.contains(collection.id) }.count
    }

    // MARK: Data

    @MainActor
    private func reload() async {
        do {
            let repo = appModel.container.bookRepo
            collections = try await repo.collections()
            memberships = try await repo.collectionIDsByBook()
            tags = try await repo.tags()
            tagUsage = try await repo.tagUsageCounts()
            totalBooks = try await repo.countBooks()
            errorMessage = nil
        } catch {
            errorMessage = "Could not load collections and tags."
        }
    }

    @MainActor
    private func createCurrent() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !isWorking else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                switch tab {
                case .collections:
                    _ = try await appModel.container.bookRepo.createCollection(name: name)
                case .tags:
                    _ = try await appModel.container.bookRepo.createTag(name: name)
                }
                newName = ""
                await reload()
                appModel.bumpDataRevision()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    @MainActor
    private func rename(_ target: RenameTarget) {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renameTarget = nil
        guard !name.isEmpty else {
            errorMessage = "Name cannot be empty."
            return
        }
        Task {
            do {
                switch target {
                case let .collection(collection):
                    try await appModel.container.bookRepo.renameCollection(id: collection.id, name: name)
                case let .tag(tag):
                    try await appModel.container.bookRepo.renameTag(id: tag.id, name: name)
                }
                await reload()
                appModel.bumpDataRevision()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    @MainActor
    private func delete(_ target: DeleteTarget) {
        deleteTarget = nil
        Task {
            do {
                switch target {
                case let .collection(collection):
                    try await appModel.container.bookRepo.deleteCollection(id: collection.id)
                    if selectedID == collection.id {
                        onSelect(nil)
                    }
                case let .tag(tag):
                    try await appModel.container.bookRepo.deleteTag(id: tag.id)
                }
                await reload()
                appModel.bumpDataRevision()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
