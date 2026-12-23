import UIKit
import UniformTypeIdentifiers

/// Presents the system Files picker in copy mode for app-owned imports.
///
/// Copy mode is deliberate: sideloading signers such as FlareStore keep the
/// bundle ID while signing with a different provisioning profile, and
/// in-place File Provider URLs can fail their identity check (leaving SwiftUI
/// `.fileImporter` stuck or silently returning no usable URL). Copying into
/// the app container makes the picked file locally readable immediately.
///
/// `contentTypes` defaults to `.data` so CSV/backup files with provider-
/// supplied or dynamic UTIs remain selectable; callers validate contents.
@MainActor
final class CopyDocumentPicker: NSObject, UIDocumentPickerDelegate {
    private var onPick: (([URL]) -> Void)?
    private var onCancel: (() -> Void)?
    private var isPresented = false

    func present(
        contentTypes: [UTType] = [.data],
        allowsMultipleSelection: Bool = false,
        onPick: @escaping ([URL]) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        guard !isPresented else { return }
        guard let presenter = UIApplication.shared.rectoTopViewController() else {
            onCancel()
            return
        }

        self.onPick = onPick
        self.onCancel = onCancel
        isPresented = true

        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: contentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let callback = onPick
        reset()
        callback?(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let callback = onCancel
        reset()
        callback?()
    }

    private func reset() {
        isPresented = false
        onPick = nil
        onCancel = nil
    }
}
