import Foundation

public enum FootageImportError: LocalizedError {
    case sourceMustBeDirectory
    case dcimFolderNotFound
    case destinationMustBeLocal
    case sourceAndDestinationOverlap
    case nameConflicts([String])
    case enumerationFailed(String)
    case copyFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case .sourceMustBeDirectory:
            return "Choose a mounted volume root or its DCIM folder."
        case .dcimFolderNotFound:
            return "The selected folder does not contain a DCIM folder."
        case .destinationMustBeLocal:
            return "Choose a destination on a local volume."
        case .sourceAndDestinationOverlap:
            return "The source media folder and destination must be separate."
        case .nameConflicts(let names):
            return "Files with these names already exist with different contents: \(names.joined(separator: ", ")). Rename or move the destination files, then import again."
        case .enumerationFailed(let message):
            return "Couldn't read every media folder: \(message)"
        case .copyFailed(let name, let message):
            return "Couldn't import \(name): \(message)"
        }
    }
}

/// Copies new DJI camera videos from a selected DCIM folder or mounted volume root.
/// Videos are placed flat in the destination; identical existing files are skipped.
public enum FootageImport {
    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "lrf"]

    public static func copy(from source: URL, to destination: URL, microphone: Bool = false) throws -> [URL] {
        guard source.isFileURL, destination.isFileURL else {
            throw FootageImportError.sourceMustBeDirectory
        }

        let fileManager = FileManager.default
        let selectedSource = source.standardizedFileURL
        let selectedValues = try selectedSource.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard selectedValues.isSymbolicLink != true, selectedValues.isDirectory == true else {
            throw FootageImportError.sourceMustBeDirectory
        }

        let selectedName = selectedSource.lastPathComponent
        let dcim: URL
        let extensions: Set<String> = microphone ? ["wav"] : Self.videoExtensions
        if microphone || selectedName.compare("DCIM", options: [.caseInsensitive]) == .orderedSame {
            dcim = selectedSource.resolvingSymlinksInPath()
        } else {
            let candidate = selectedSource.appendingPathComponent("DCIM", isDirectory: true)
            let candidateValues = try? candidate.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard candidateValues?.isSymbolicLink != true, candidateValues?.isDirectory == true else {
                throw FootageImportError.dcimFolderNotFound
            }
            dcim = candidate.resolvingSymlinksInPath()
        }

        let destinationDirectory = destination.standardizedFileURL.resolvingSymlinksInPath()
        guard !containsPath(destinationDirectory, inside: dcim),
              !containsPath(dcim, inside: destinationDirectory) else {
            throw FootageImportError.sourceAndDestinationOverlap
        }

        try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let destinationValues = try destinationDirectory.resourceValues(forKeys: [.volumeIsLocalKey])
        guard destinationValues.volumeIsLocal == true else {
            throw FootageImportError.destinationMustBeLocal
        }

        let caseSensitive = (try? destinationDirectory.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?
            .volumeSupportsCaseSensitiveNames ?? false
        let sourceFiles = try mediaFiles(in: dcim, extensions: extensions)
        let byName = try uniqueFiles(sourceFiles, caseSensitive: caseSensitive)

        var toCopy: [(name: String, source: URL)] = []
        var conflicts = [String]()
        for file in byName.values.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = file.lastPathComponent
            let target = destinationDirectory.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: target.path) else {
                toCopy.append((name, file))
                continue
            }

            let values = try target.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true || values.isRegularFile != true {
                conflicts.append(name)
            } else if !fileManager.contentsEqual(atPath: file.path, andPath: target.path) {
                conflicts.append(name)
            }
        }

        guard conflicts.isEmpty else {
            throw FootageImportError.nameConflicts(conflicts.sorted())
        }

        guard !toCopy.isEmpty else { return [] }
        let staging = destinationDirectory.appendingPathComponent(".openpocket-import-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: staging) }

        for item in toCopy {
            let stagedFile = staging.appendingPathComponent(item.name)
            do {
                try fileManager.copyItem(at: item.source, to: stagedFile)
            } catch {
                throw FootageImportError.copyFailed(item.name, error.localizedDescription)
            }
        }

        var imported = [URL]()
        for item in toCopy {
            let stagedFile = staging.appendingPathComponent(item.name)
            let target = destinationDirectory.appendingPathComponent(item.name)
            do {
                try fileManager.moveItem(at: stagedFile, to: target)
                imported.append(target)
            } catch {
                if fileManager.fileExists(atPath: target.path),
                   fileManager.contentsEqual(atPath: stagedFile.path, andPath: target.path) {
                    continue
                }
                if fileManager.fileExists(atPath: target.path) {
                    throw FootageImportError.nameConflicts([item.name])
                }
                throw FootageImportError.copyFailed(item.name, error.localizedDescription)
            }
        }
        return imported
    }

    private static func mediaFiles(in root: URL, extensions: Set<String>) throws -> [URL] {
        let fileManager = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        var enumerationError: Error?
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants],
            errorHandler: { _, error in
                enumerationError = error
                return false
            }
        ) else {
            throw FootageImportError.enumerationFailed("The folder couldn't be opened.")
        }

        var files = [URL]()
        while let url = enumerator.nextObject() as? URL {
            let values = try url.resourceValues(forKeys: Set(keys))
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            guard values.isRegularFile == true,
                  extensions.contains(url.pathExtension.lowercased()) else { continue }
            files.append(url)
        }
        if let enumerationError {
            throw FootageImportError.enumerationFailed(enumerationError.localizedDescription)
        }
        return files.sorted { $0.path < $1.path }
    }

    private static func uniqueFiles(_ files: [URL], caseSensitive: Bool) throws -> [String: URL] {
        var unique = [String: URL]()
        var conflicts = [String]()
        for file in files {
            let name = file.lastPathComponent
            let key = caseSensitive ? name : name.lowercased()
            guard let existing = unique[key] else {
                unique[key] = file
                continue
            }
            if !FileManager.default.contentsEqual(atPath: existing.path, andPath: file.path) {
                conflicts.append(name)
            }
        }
        guard conflicts.isEmpty else {
            throw FootageImportError.nameConflicts(Array(Set(conflicts)).sorted())
        }
        return unique
    }

    private static func containsPath(_ child: URL, inside parent: URL) -> Bool {
        let childComponents = child.standardizedFileURL.pathComponents
        let parentComponents = parent.standardizedFileURL.pathComponents
        guard childComponents.count >= parentComponents.count else { return false }
        return childComponents.starts(with: parentComponents)
    }
}
