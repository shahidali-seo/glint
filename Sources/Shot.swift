import AppKit
import Vision

/// A finished screenshot, with its annotations drawn in.
@MainActor
struct Shot {
    let image: CGImage
    /// Size on screen in points. Recorded in the file so a Retina image opens at its real size.
    let size: CGSize

    private var bitmap: NSBitmapImageRep {
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = size
        return bitmap
    }

    var png: Data { bitmap.representation(using: .png, properties: [:])! }

    func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        pasteboard.setData(bitmap.tiffRepresentation, forType: .tiff)
    }

    static func fileName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screenshot \(formatter.string(from: Date())).png"
    }

    /// Text and QR code contents found in the image, read on this Mac by Apple's Vision framework.
    nonisolated static func text(in image: CGImage) async throws -> String {
        try await Task.detached {
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.automaticallyDetectsLanguage = true
            let codes = VNDetectBarcodesRequest()
            try VNImageRequestHandler(cgImage: image).perform([text, codes])
            let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return (lines + (codes.results ?? []).compactMap(\.payloadStringValue)).joined(separator: "\n")
        }.value
    }
}
