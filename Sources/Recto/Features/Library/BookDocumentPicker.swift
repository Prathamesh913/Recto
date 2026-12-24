import UIKit
import UniformTypeIdentifiers

extension UTType {
    static let rectoEPUB = UTType(filenameExtension: "epub")
        ?? UTType(importedAs: "org.idpf.epub-container")
    static let rectoCBZ = UTType(exportedAs: "com.recto.comicbook-zip")
}

/// Presents the system Files picker in copy mode.
///
/// Copy mode is deliberate: sideloading signers such as FlareStore keep the
/// app's bundle ID while signing with a different explicit provisioning
/// profile. In-place open (`asCopy: false`) then fails its File Provider
/// identity check, leaving the Files picker spinning or returning nothing.
/// Importing a copy hands Recto local files in its container and works under
/// both normal and re-signed installs.
@MainActor
final class BookDocumentPicker: NSObject, UIDocumentPickerDelegate {
    private var onPick: (([URL]) -> Void)?
    private var onCancel: (() -> Void)?
    private var isPresented = false

    func present(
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
            forOpeningContentTypes: [.rectoEPUB, .rectoCBZ],
            asCopy: true
        )
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        NSLog("[RectoImport] presenting copy-mode book picker")
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        NSLog("[RectoImport] picker returned %d URL(s)", urls.count)
        let callback = onPick
        reset()
        callback?(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        NSLog("[RectoImport] picker cancelled")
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
