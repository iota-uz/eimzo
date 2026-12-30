import AppKit
import Foundation
import UniformTypeIdentifiers

/// The app's own folder of key files, so a key can simply be *added* — dropped on the window,
/// picked in a dialog, opened from the Finder — without the person knowing anything about
/// `DSKEYS` or search folders. `MacPlatform.volumesRoots()` always includes it.
///
/// Two rules, because these files are signing keys and often exist nowhere else:
/// - adding only ever copies; the file the person picked is left exactly where it was;
/// - nothing here overwrites or erases a key. A different key under a name already taken gets a
///   numbered name, and removing one moves it to the Trash.
enum KeyLibrary {
    static let fileExtensions: Set<String> = ["pfx", "yks"]
    /// Real key files are a few kilobytes. Anything bigger is not one, and is not worth reading.
    private static let maxBytes = 5_000_000

    static var contentTypes: [UTType] {
        fileExtensions.sorted().compactMap { UTType(filenameExtension: $0) }
    }

    static var directory: URL {
        AppDirectories.appSupportDirectory().appendingPathComponent("Keys", isDirectory: true)
    }

    /// Creates the folder if needed, readable by its owner only.
    static func prepare() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    static func contains(path: String) -> Bool {
        URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL.path
            == directory.standardizedFileURL.path
    }

    enum CopyOutcome: Sendable {
        case added(path: String)
        case alreadyThere(path: String)
        case rejected(name: String)
    }

    /// Copies each key file into the library. A folder stands for the key files directly inside
    /// it and inside its `DSKEYS`, which is what dropping a whole USB stick means.
    /// Does file I/O; call it off the main actor.
    static func copyIn(_ urls: [URL]) -> [CopyOutcome] {
        guard (try? prepare()) != nil else {
            return urls.map { .rejected(name: $0.lastPathComponent) }
        }
        return urls.flatMap { url -> [CopyOutcome] in
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            guard isDirectory.boolValue else { return [copyOne(url)] }
            let found = [url, url.appendingPathComponent("DSKEYS", isDirectory: true)].flatMap(keyFiles(in:))
            return found.isEmpty ? [.rejected(name: url.lastPathComponent)] : found.map(copyOne)
        }
    }

    /// Undoes one `added` copy that turned out not to be a readable key. Only ever deletes a file
    /// this app itself wrote a moment ago.
    static func discardCopy(path: String) {
        guard contains(path: path) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    static func moveToTrash(path: String) throws {
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
    }

    private static func keyFiles(in folder: URL) -> [URL] {
        let contents = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return contents
            .filter { fileExtensions.contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func copyOne(_ source: URL) -> CopyOutcome {
        let name = source.lastPathComponent
        let ext = source.pathExtension.lowercased()
        let values = try? source.resourceValues(forKeys: [.fileSizeKey])
        guard fileExtensions.contains(ext), !name.hasPrefix("."),
              let size = values?.fileSize, size > 0, size <= maxBytes,
              let data = try? Data(contentsOf: source)
        else { return .rejected(name: name) }

        let stem = source.deletingPathExtension().lastPathComponent
        for attempt in 1...99 {
            let candidate = attempt == 1 ? stem : "\(stem)-\(attempt)"
            let target = directory.appendingPathComponent("\(candidate).\(ext)")
            if let existing = try? Data(contentsOf: target) {
                if existing == data { return .alreadyThere(path: target.path) }
                continue
            }
            return write(data, to: target) ? .added(path: target.path) : .rejected(name: name)
        }
        return .rejected(name: name)
    }

    /// `O_EXCL` and mode 0600 from the first byte: never replaces a file, and the key is never
    /// readable by anyone else, however briefly.
    private static func write(_ data: Data, to target: URL) -> Bool {
        let descriptor = open(target.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { return false }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            return true
        } catch {
            try? FileManager.default.removeItem(at: target)
            return false
        }
    }
}

/// What adding keys did, in terms a person can be told about.
struct AddKeysResult {
    var added: [String] = []
    var alreadyThere: [String] = []
    var rejected: [String] = []

    /// `nil` unless something was refused. A new key shows up in the list, and one that was
    /// already there gets selected in it, which says enough.
    func message(locale: Locale) -> String? {
        guard !rejected.isEmpty else { return nil }
        return locale.localizedAppString("Not a key file, or the file is damaged: %@", rejected.joined(separator: ", "))
    }
}

@MainActor
enum KeyPicker {
    /// The "Add Key" dialog. Folders are allowed too, for a USB stick.
    static func pick() async -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = KeyLibrary.contentTypes
        NSApp.activate(ignoringOtherApps: true)
        return await withCheckedContinuation { continuation in
            panel.begin { response in
                continuation.resume(returning: response == .OK ? panel.urls : [])
            }
        }
    }
}
