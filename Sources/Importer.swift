import Foundation

/// The work engine. Everything here runs on a background queue and reports back
/// through the `log` and `progress` callbacks.
final class Importer {

    struct Options {
        var dryRun: Bool = false

        /// Snapshotted when the run starts, so changing the settings mid-import
        /// cannot split one job across two destinations.
        var insta360Folder: String = Config.insta360Folder
        var helmetFolder: String = Config.helmetFolder

        var destinations: [String] { [insta360Folder, helmetFolder] }
    }

    struct Summary {
        var moved = 0
        var renamedInPlace = 0
        var skippedAlreadyNamed = 0
        var skippedDuplicate = 0
        var skippedClutter = 0
        var failed = 0

        var failedDetail: [String] = []
    }

    private let log: (String) -> Void
    private let progress: (Double) -> Void
    private let options: Options
    private let fm = FileManager.default

    init(options: Options, log: @escaping (String) -> Void, progress: @escaping (Double) -> Void) {
        self.options = options
        self.log = log
        self.progress = progress
    }

    // MARK: - Import (the droplet path)

    /// Sort, rename and move everything under the dropped items.
    func importDrops(_ drops: [URL]) -> Summary {
        var summary = Summary()

        if options.dryRun { log("--- DRY RUN: nothing will actually be moved ---") }

        let roots = Config.requiredVolumeRoots(options.destinations)
        guard VolumeMounter.ensureMounted(roots, log: log) else {
            summary.failed += 1
            summary.failedDetail.append("a destination volume could not be mounted")
            return summary
        }

        for drop in drops {
            log("")
            log("=== \(drop.path) ===")

            if let reason = refusalReason(for: drop) {
                log("!! Skipped -- \(reason)")
                summary.failed += 1
                summary.failedDetail.append("\(drop.lastPathComponent): \(reason)")
                continue
            }

            let files = collectFiles(under: drop, summary: &summary)
            guard !files.isEmpty else {
                log("No media files found here.")
                continue
            }

            let (isInsta, reason) = detectInsta360(root: drop, files: files)
            log(isInsta
                ? "Treating as an Insta360 source (\(reason)) -> \(options.insta360Folder)"
                : "Treating as a normal source (\(reason)) -> \(options.helmetFolder)")
            log("\(files.count) file\(files.count == 1 ? "" : "s") to process.")

            for (index, file) in files.enumerated() {
                progress(Double(index) / Double(files.count))
                move(file, sourceIsInsta360: isInsta, summary: &summary)
            }
        }

        progress(1.0)
        return summary
    }

    // MARK: - Rename only (the launched-by-hand path)

    /// Rename in place, without moving anything. Files that already carry a date
    /// are left untouched.
    func renameOnly(in folder: URL) -> Summary {
        var summary = Summary()

        if options.dryRun { log("--- DRY RUN: nothing will actually be renamed ---") }
        log("=== Rename only: \(folder.path) ===")

        let files = collectFiles(under: folder, summary: &summary)
        guard !files.isEmpty else {
            log("No media files found here.")
            return summary
        }
        log("\(files.count) file\(files.count == 1 ? "" : "s") to check.")

        for (index, file) in files.enumerated() {
            progress(Double(index) / Double(files.count))

            let base = file.deletingPathExtension().lastPathComponent
            if !Config.isRenameable(file) {
                summary.skippedAlreadyNamed += 1
                log("  = \(file.lastPathComponent)  (not a media file, left alone)")
                continue
            }
            if FileNaming.isAlreadyStamped(base) {
                summary.skippedAlreadyNamed += 1
                log("  = \(file.lastPathComponent)  (already dated, left alone)")
                continue
            }
            guard let (stamp, source) = FileNaming.newStamp(for: file) else {
                summary.skippedAlreadyNamed += 1
                log("  = \(file.lastPathComponent)  (no usable date found, left alone)")
                continue
            }

            let ext = file.pathExtension
            let target = uniqueURL(in: file.deletingLastPathComponent(), stamp: stamp, ext: ext)

            if target.lastPathComponent == file.lastPathComponent {
                summary.skippedAlreadyNamed += 1
                continue
            }

            if options.dryRun {
                log("  ~ \(file.lastPathComponent) -> \(target.lastPathComponent)  (\(source))")
                summary.renamedInPlace += 1
                continue
            }

            do {
                try fm.moveItem(at: file, to: target)
                summary.renamedInPlace += 1
                log("  ~ \(file.lastPathComponent) -> \(target.lastPathComponent)  (\(source))")
            } catch {
                summary.failed += 1
                let detail = "\(file.lastPathComponent): \(error.localizedDescription)"
                summary.failedDetail.append(detail)
                log("  !! rename failed -- \(detail)")
            }
        }

        progress(1.0)
        return summary
    }

    // MARK: - Moving one file

    private func move(_ file: URL, sourceIsInsta360: Bool, summary: inout Summary) {
        let destFolder = Config.destination(for: file, sourceIsInsta360: sourceIsInsta360,
                                           insta360Folder: options.insta360Folder,
                                           helmetFolder: options.helmetFolder)
        let destDir = URL(fileURLWithPath: destFolder, isDirectory: true)
        let ext = file.pathExtension

        // Work out the name it should land under.
        let base = file.deletingPathExtension().lastPathComponent
        var stamp = base
        var sourceNote = "already dated"

        if !Config.isRenameable(file) {
            sourceNote = "not a media file, name kept"
        } else if let (newStamp, source) = FileNaming.newStamp(for: file) {
            stamp = newStamp
            sourceNote = source.description
        }

        if !options.dryRun {
            do {
                try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
            } catch {
                summary.failed += 1
                let detail = "could not create \(destFolder): \(error.localizedDescription)"
                summary.failedDetail.append(detail)
                log("  !! \(detail)")
                return
            }
        }

        // A file already sitting there with the same name and the same size is the
        // same clip re-imported. Leave the source alone rather than making a copy.
        let plain = destDir.appendingPathComponent(ext.isEmpty ? stamp : "\(stamp).\(ext)")
        if fm.fileExists(atPath: plain.path),
           let a = sizeOf(file), let b = sizeOf(plain), a == b {
            summary.skippedDuplicate += 1
            log("  = \(file.lastPathComponent)  (already in \(destDir.lastPathComponent) as \(plain.lastPathComponent), left on card)")
            return
        }

        let target = uniqueURL(in: destDir, stamp: stamp, ext: ext)
        let sizeNote = sizeOf(file).map { "  [\(byteString($0))]" } ?? ""

        if options.dryRun {
            log("  > \(file.lastPathComponent) -> \(destDir.lastPathComponent)/\(target.lastPathComponent)  (\(sourceNote))\(sizeNote)")
            summary.moved += 1
            return
        }

        do {
            try fm.moveItem(at: file, to: target)
            summary.moved += 1
            log("  > \(file.lastPathComponent) -> \(destDir.lastPathComponent)/\(target.lastPathComponent)  (\(sourceNote))\(sizeNote)")
        } catch {
            summary.failed += 1
            let detail = "\(file.lastPathComponent): \(error.localizedDescription)"
            summary.failedDetail.append(detail)
            log("  !! move failed -- \(detail)")
        }
    }

    // MARK: - Helpers

    /// Guards against dropping a destination folder (or something inside one) onto
    /// the app, which would otherwise shuffle files on top of themselves.
    private func refusalReason(for drop: URL) -> String? {
        let dropPath = drop.standardizedFileURL.resolvingSymlinksInPath().path

        for dest in options.destinations {
            let destPath = URL(fileURLWithPath: dest).standardizedFileURL.path
            if dropPath == destPath {
                return "this is the \(URL(fileURLWithPath: dest).lastPathComponent) destination folder itself"
            }
            if dropPath.hasPrefix(destPath + "/") {
                return "this is already inside \(dest)"
            }
        }
        return nil
    }

    /// Recursive walk, skipping hidden files, camera housekeeping and directories.
    private func collectFiles(under root: URL, summary: inout Summary) -> [URL] {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir) else {
            log("!! \(root.path) does not exist.")
            return []
        }

        if !isDir.boolValue {
            if Config.isClutter(root) {
                summary.skippedClutter += 1
                return []
            }
            return [root]
        }

        var found: [URL] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey]
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                         options: [.skipsPackageDescendants]) else {
            return []
        }

        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if url.lastPathComponent.hasPrefix(".") { walker.skipDescendants() }
                continue
            }
            guard values?.isRegularFile == true else { continue }
            if Config.isClutter(url) {
                summary.skippedClutter += 1
                continue
            }
            found.append(url)
        }

        return found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Is this an Insta360 card? Either the volume is named Insta360-something, or
    /// the folder contains the camera's own file types.
    private func detectInsta360(root: URL, files: [URL]) -> (Bool, String) {
        if let name = try? root.resourceValues(forKeys: [.volumeNameKey]).volumeName,
           name.lowercased().hasPrefix("insta360") {
            return (true, "volume is \"\(name)\"")
        }

        // Fall back to the raw path, which covers a folder already copied off the card
        // into somewhere like ~/Desktop/Insta360 X5 backup.
        for component in root.pathComponents where component.lowercased().hasPrefix("insta360") {
            return (true, "path contains \"\(component)\"")
        }

        for file in files where Config.insta360Markers.contains(file.pathExtension.lowercased()) {
            return (true, "found .\(file.pathExtension.lowercased()) files")
        }

        return (false, "no Insta360 markers")
    }

    /// `2026-06-23_09-59-28.insv`, or `-1`, `-2` ... if that is taken.
    private func uniqueURL(in dir: URL, stamp: String, ext: String) -> URL {
        func url(_ name: String) -> URL {
            dir.appendingPathComponent(ext.isEmpty ? name : "\(name).\(ext)")
        }

        var candidate = url(stamp)
        var counter = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = url("\(stamp)-\(counter)")
            counter += 1
            if counter > 500 { break }
        }
        return candidate
    }

    private func sizeOf(_ url: URL) -> Int64? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return nil }
        return Int64(size)
    }

    private func byteString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
