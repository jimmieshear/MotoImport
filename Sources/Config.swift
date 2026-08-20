import Foundation

/// Paths, extension lists and routing rules.
///
/// The two destination folders are user-configurable and live in UserDefaults;
/// everything else is a compile-time constant.
enum Config {

    // MARK: - Destinations

    static let defaultInsta360Folder = "/Volumes/Motorcycle/Insta360"
    static let defaultHelmetFolder = "/Volumes/Motorcycle/Helmet"

    private static let insta360Key = "Insta360DestinationPath"
    private static let helmetKey = "HelmetDestinationPath"

    /// Where Insta360 footage goes. Setting this to an empty string restores the default.
    static var insta360Folder: String {
        get { normalized(UserDefaults.standard.string(forKey: insta360Key)) ?? defaultInsta360Folder }
        set { UserDefaults.standard.set(normalized(newValue), forKey: insta360Key) }
    }

    /// Where everything else goes. Setting this to an empty string restores the default.
    static var helmetFolder: String {
        get { normalized(UserDefaults.standard.string(forKey: helmetKey)) ?? defaultHelmetFolder }
        set { UserDefaults.standard.set(normalized(newValue), forKey: helmetKey) }
    }

    static var usingDefaultDestinations: Bool {
        insta360Folder == defaultInsta360Folder && helmetFolder == defaultHelmetFolder
    }

    static func restoreDefaultDestinations() {
        UserDefaults.standard.removeObject(forKey: insta360Key)
        UserDefaults.standard.removeObject(forKey: helmetKey)
    }

    /// Tidies a path typed by hand: trims spaces, expands `~`, drops trailing slashes.
    /// Returns nil for anything empty, which is what makes the defaults come back.
    static func normalized(_ path: String?) -> String? {
        guard var p = path?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else {
            return nil
        }
        p = (p as NSString).expandingTildeInPath
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        return p.isEmpty || p == "/" ? nil : p
    }

    // MARK: - Volumes

    /// `/Volumes/Motorcycle/Insta360` -> `/Volumes/Motorcycle`.
    /// nil when the path is not on a mounted volume (somewhere under the home
    /// folder, say), in which case there is nothing to mount.
    static func volumeRoot(for path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2, parts[0] == "Volumes" else { return nil }
        return "/Volumes/\(parts[1])"
    }

    static func volumeName(for path: String) -> String? {
        volumeRoot(for: path).map { URL(fileURLWithPath: $0).lastPathComponent }
    }

    /// The volumes that need to be mounted before these destinations can be used,
    /// de-duplicated and in order.
    static func requiredVolumeRoots(_ destinations: [String]) -> [String] {
        var seen = Set<String>()
        var roots: [String] = []
        for dest in destinations {
            guard let root = volumeRoot(for: dest), !seen.contains(root) else { continue }
            seen.insert(root)
            roots.append(root)
        }
        return roots
    }

    /// Fallback share URL for the original Motorcycle NAS. Only used if nothing has
    /// been learned yet; see VolumeMounter.rememberShareURL.
    static let fallbackShareURL = "smb://plexuser@UNAS-Pro._smb._tcp.local/Motorcycle"
    static let fallbackShareMountPoint = "/Volumes/Motorcycle"

    // MARK: - File types

    /// Files produced by the Insta360 cameras. These always go to the Insta360
    /// folder, no matter which volume they were dropped from.
    static let insta360Extensions: Set<String> = ["insv", "insp", "lrv", "dng"]

    /// Extensions that mark a folder as an Insta360 card even if the volume name
    /// does not.
    static let insta360Markers: Set<String> = ["lrv", "insv", "insp"]

    /// Camera housekeeping files. These stay on the card.
    /// ".pb" are the Insta360 sidecar metadata files -- there are none in the
    /// existing Insta360 folder, so they are treated as clutter. Remove "pb" from
    /// this list if you ever want them carried across.
    static let clutterExtensions: Set<String> = [
        "list", "succ", "lck", "ini", "db", "tmp", "plist", "editinfo", "log", "pb",
    ]

    /// Extensions that get date-stamped names. Anything else (a .txt, .gpx, .pdf
    /// that happens to be in the folder) is still moved, but keeps its own name --
    /// a timestamp is useless on a document.
    static let renameableExtensions: Set<String> = [
        // video
        "mp4", "mov", "m4v", "avi", "mts", "m2ts", "mkv", "mpg", "mpeg", "wmv",
        "flv", "3gp", "360", "insv", "lrv", "insp",
        // stills
        "jpg", "jpeg", "png", "heic", "heif", "dng", "raw", "cr2", "cr3", "nef",
        "arw", "orf", "rw2", "tif", "tiff", "gif", "webp",
    ]

    static func isRenameable(_ url: URL) -> Bool {
        renameableExtensions.contains(url.pathExtension.lowercased())
    }

    /// True for files that should be left where they are.
    static func isClutter(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        if name.hasPrefix(".") { return true }
        let ext = url.pathExtension.lowercased()
        // "VID_20260602_135546_00_012.insv.thumb440x696" and friends.
        if ext.hasPrefix("thumb") { return true }
        return clutterExtensions.contains(ext)
    }

    /// Which of the two destinations a given file belongs in.
    static func destination(for url: URL, sourceIsInsta360: Bool,
                            insta360Folder: String, helmetFolder: String) -> String {
        if insta360Extensions.contains(url.pathExtension.lowercased()) {
            return insta360Folder
        }
        return sourceIsInsta360 ? insta360Folder : helmetFolder
    }

    static var logFileURL: URL {
        let logs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        return logs.appendingPathComponent("MotoImport.log")
    }
}
