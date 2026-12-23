import SwiftUI
import UIKit
import RectoCore

struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(RectoColors.hairline)
            .frame(height: 0.5)
            .accessibilityHidden(true)
    }
}

struct ProgressHairline: View {
    let progress: Double
    var tint: Color = RectoColors.accent
    var track: Color = Color.primary.opacity(0.12)
    var height: CGFloat = 2

    var body: some View {
        GeometryReader { proxy in
            let fraction = min(max(progress, 0), 1)
            ZStack(alignment: .leading) {
                Rectangle().fill(track)
                Rectangle().fill(tint).frame(width: proxy.size.width * CGFloat(fraction))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct RectoProgressBar: View {
    let progress: Double
    var tint: Color = RectoColors.accent
    var track: Color = RectoColors.bgSubtle
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { proxy in
            let fraction = min(max(progress, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(tint).frame(width: max(proxy.size.width * CGFloat(fraction), fraction > 0 ? 2 : 0))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct RectoPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(RectoColors.onAccent)
            .padding(.horizontal, RectoSpacing.lg)
            .frame(minHeight: 44)
            .background(RectoColors.accent.opacity(configuration.isPressed ? 0.84 : 1))
            .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct RectoSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(RectoColors.textPrimary)
            .padding(.horizontal, RectoSpacing.md)
            .frame(minHeight: 44)
            .background(RectoColors.bgSubtle.opacity(configuration.isPressed ? 0.65 : 1))
            .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
    }
}

struct RectoIconButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .regular))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    var swatchColor: Color? = nil
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let swatchColor {
                    Circle()
                        .fill(swatchColor)
                        .frame(width: 9, height: 9)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(isSelected ? RectoType.chipSelected : RectoType.chip)
                    .foregroundStyle(isSelected ? RectoColors.textPrimary : RectoColors.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, RectoLibraryMetrics.chipHorizontalPadding)
            .frame(height: RectoLibraryMetrics.chipHeight)
            .rectoGlassPill(selected: isSelected)
            .padding(.vertical, (RectoLibraryMetrics.chipHitHeight - RectoLibraryMetrics.chipHeight) / 2)
            .frame(minHeight: RectoLibraryMetrics.chipHitHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Quiet tactile press feedback shared by tabs, reader overlays and HUD controls.
/// Scale is disabled under Reduce Motion; the opacity press cue still applies.
struct RectoTactileButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

enum RectoAccessibility {
    static func announce(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        UIAccessibility.post(notification: .announcement, argument: trimmed)
    }
}

struct SectionLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(RectoType.sectionLabel())
            .foregroundStyle(RectoColors.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SheetHeader: View {
    let title: String
    var subtitle: String?
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: RectoSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(RectoColors.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(RectoColors.textSecondary)
                }
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(RectoColors.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(RectoColors.bgSubtle)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.leading, RectoSpacing.lg)
        .padding(.trailing, RectoSpacing.md)
        .padding(.top, RectoSpacing.md)
        .padding(.bottom, RectoSpacing.xs)
    }
}

struct EmptyStateMessage: View {
    let headline: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: RectoSpacing.sm) {
            Text(headline)
                .font(RectoType.editorialTitle(22))
                .foregroundStyle(RectoColors.textPrimary)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(RectoColors.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(RectoSecondaryButtonStyle())
                    .padding(.top, RectoSpacing.xs)
            }
        }
        .padding(RectoSpacing.xl)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Share sheet

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var completion: (() -> Void)?

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            completion?()
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - Toast / notice

struct RectoToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(RectoColors.invertedText)
            .padding(.horizontal, RectoSpacing.md)
            .padding(.vertical, RectoSpacing.sm)
            .background(RectoColors.textPrimary)
            .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
            .padding(.horizontal, RectoSpacing.lg)
            .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - UIKit helpers

extension UIApplication {
    func rectoTopViewController() -> UIViewController? {
        let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    func rectoPresent(_ viewController: UIViewController, animated: Bool = true) {
        rectoTopViewController()?.present(viewController, animated: animated)
    }
}

struct DictionaryPresenter {
    static func present(term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let word = trimmed.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).first.map(String.init) ?? trimmed
        if UIReferenceLibraryViewController.dictionaryHasDefinition(forTerm: word) {
            UIApplication.shared.rectoPresent(UIReferenceLibraryViewController(term: word))
        } else {
            UIApplication.shared.rectoPresent(UIReferenceLibraryViewController(term: word))
        }
    }
}
