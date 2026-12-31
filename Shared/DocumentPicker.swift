import SwiftUI
import UniformTypeIdentifiers

/// Feuille Fichiers : import (copie locale) ou export d'un document.
struct DocumentPicker: UIViewControllerRepresentable {
    enum Request: Identifiable {
        case importWAV, importJSON, export(URL)
        var id: String {
            switch self {
            case .importWAV: return "wav"
            case .importJSON: return "json"
            case .export(let url): return url.path
            }
        }
    }

    let request: Request
    var onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker: UIDocumentPickerViewController
        switch request {
        case .importWAV:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.wav], asCopy: true)
            picker.allowsMultipleSelection = true
        case .importJSON:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        case .export(let url):
            picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
    }
}
