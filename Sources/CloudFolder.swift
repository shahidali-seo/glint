import Foundation

/// The folder "Save to Cloud" writes to. It belongs to a sync app the user already has, such as
/// Google Drive or Dropbox. That app does the uploading, so Glint never sees an account or password.
enum CloudFolder {
    private static let key = "cloudFolder"

    static var current: URL? {
        get { UserDefaults.standard.string(forKey: key).map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { UserDefaults.standard.set(newValue?.path, forKey: key) }
    }

    /// Sync folders set up on this Mac.
    static func services() -> [(name: String, root: URL)] {
        let library = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library")
        let storage = library.appending(path: "CloudStorage")
        var roots = ((try? FileManager.default.contentsOfDirectory(atPath: storage.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted()
            .map { storage.appending(path: $0) }
        let iCloud = library.appending(path: "Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: iCloud.path) { roots.append(iCloud) }
        return roots.map { (name(of: $0), $0) }
    }

    /// "…/Library/CloudStorage/GoogleDrive-me@example.com/My Drive/Shots" becomes "Google Drive (me@example.com)".
    static func name(of folder: URL) -> String {
        let parts = folder.pathComponents
        if parts.contains("com~apple~CloudDocs") { return "iCloud Drive" }
        guard let index = parts.firstIndex(of: "CloudStorage"), index + 1 < parts.count else { return folder.lastPathComponent }
        let pieces = parts[index + 1].split(separator: "-", maxSplits: 1).map(String.init)
        let service = ["GoogleDrive": "Google Drive", "ProtonDrive": "Proton Drive"][pieces[0]] ?? pieces[0]
        return pieces.count > 1 && pieces[1].contains("@") ? "\(service) (\(pieces[1]))" : service
    }
}
