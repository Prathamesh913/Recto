import UIKit
import UniformTypeIdentifiers

/// Presents the Files picker in copy mode for Kindle HTML notebook exports.
///
/// Copy mode avoids the sideloaded-signing File Provider identity failure that
/// breaks in-place pickers on re-signed builds. Only HTML exports are offered.
@MainActor
final class KindleNotebookPicker: NSObject, UIDocumentPickerDelegate {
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

        var types: [UTType] = [.html]
        if let xhtml = UTType(filenameExtension: "xhtml"), !types.contains(xhtml) {
            types.append(xhtml)
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        NSLog("[RectoKindle] presenting copy-mode HTML picker")
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        NSLog("[RectoKindle] picker returned %d URL(s)", urls.count)
        let callback = onPick
        reset()
        callback?(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        NSLog("[RectoKindle] picker cancelled")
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
