import SwiftUI
import RectoCore

struct LibraryEmptyState: View {
    let onImport: () -> Void
    let onSample: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Text("Your shelf is empty.")
                .font(RectoType.editorialTitle(30))
                .foregroundStyle(RectoColors.textPrimary)
                .multilineTextAlignment(.center)
            Text("Import a DRM-free EPUB or CBZ from Files.")
                .font(.subheadline)
                .foregroundStyle(RectoColors.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
            Button(action: onImport) {
                Label("Import EPUB or CBZ", systemImage: "plus")
                    .frame(maxWidth: 220)
            }
            .buttonStyle(RectoPrimaryButtonStyle())
            .padding(.top, 22)

            Button(action: onSample) {
                Text("Load sample book")
                    .font(.footnote)
                    .foregroundStyle(RectoColors.textSecondary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
            Spacer()
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
