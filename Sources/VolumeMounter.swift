import AppKit
import Foundation
import NetFS

/// Makes sure the volumes holding the destination folders are mounted.
///
/// Two ways to bring one back:
///   * a network share, remounted from its URL (learned while it was last mounted)
///   * a local disk, remounted by volume name via diskutil
enum VolumeMounter {

    // These are CFSTR macros in NetFS.h, so they are not exported as Swift symbols.
    private static let uiOptionKey = "UIOption" as CFString
    private static let uiOptionNoUI = "NoUI" as CFString

    private static let shareURLsKey = "ShareURLs"           // [mountPoint: urlString]
    private static let legacyShareURLKey = "MotorcycleShareURL"

    /// True when the mount point exists *and* is a real mount, not a leftover
    /// empty folder in /Volumes.
    static func isMounted(_ mountPoint: String) -> Bool {
        mountPointInfo(mountPoint) != nil
    }

    /// Ensures every given volume root is available. Blocking -- call from a
    /// background queue. Returns false if any of them could not be mounted.
    static func ensureMounted(_ roots: [String], log: @escaping (String) -> Void) -> Bool {
        for root in roots where !ensureMounted(volumeRoot: root, log: log) {
            return false
        }
        return true
    }

    static func ensureMounted(volumeRoot root: String, log: @escaping (String) -> Void) -> Bool {
        if isMounted(root) {
            rememberShareURL(for: root)
            return true
        }

        let name = URL(fileURLWithPath: root).lastPathComponent
        log("\(name) is not mounted. Trying to mount it ...")

        // A known network share: mount it from its URL.
        if let url = shareURL(for: root) {
            if mountShare(url, at: root, log: log) { return true }
        } else {
            // A local disk: diskutil can bring it back by volume name.
            if mountLocalVolume(named: name, at: root, log: log) { return true }
        }

        log("!! Could not mount \(root). Nothing was moved.")
        log("   Connect it in the Finder and run this again.")
        return false
    }

    // MARK: - Network shares

    private static func mountShare(_ url: URL, at root: String,
                                   log: @escaping (String) -> Void) -> Bool {
        log("Mounting \(redacted(url)) ...")

        // First try a silent mount using credentials already in the keychain.
        var mountpoints: Unmanaged<CFArray>?
        let openOptions = NSMutableDictionary()
        openOptions[uiOptionKey] = uiOptionNoUI
        let status = NetFSMountURLSync(url as CFURL, nil, nil, nil, openOptions, nil, &mountpoints)
        mountpoints?.release()

        if status == 0, waitForMount(root, seconds: 10) {
            log("Mounted \(root).")
            rememberShareURL(for: root)
            return true
        }

        // Silent mount failed (usually no saved password). Hand it to the Finder,
        // which will show the standard authentication sheet.
        log("Silent mount did not succeed (status \(status)). Asking the Finder to connect ...")
        DispatchQueue.main.async { NSWorkspace.shared.open(url) }

        if waitForMount(root, seconds: 90) {
            log("Mounted \(root).")
            rememberShareURL(for: root)
            return true
        }
        return false
    }

    // MARK: - Local disks

    private static func mountLocalVolume(named name: String, at root: String,
                                         log: @escaping (String) -> Void) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        task.arguments = ["mount", name]

        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe

        do {
            try task.run()
        } catch {
            log("   diskutil could not be run: \(error.localizedDescription)")
            return false
        }

        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        task.waitUntilExit()

        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { log("   diskutil: \(trimmed)") }

        if task.terminationStatus == 0, waitForMount(root, seconds: 20) {
            log("Mounted \(root).")
            return true
        }
        return false
    }

    // MARK: - Share URLs

    /// The share URL last seen for this mount point, if it was a network volume.
    static func shareURL(for mountPoint: String) -> URL? {
        let stored = UserDefaults.standard.dictionary(forKey: shareURLsKey) as? [String: String] ?? [:]
        if let s = stored[mountPoint], let url = URL(string: s) { return url }

        // Carried over from the first version, which only knew about Motorcycle.
        if mountPoint == Config.fallbackShareMountPoint {
            if let legacy = UserDefaults.standard.string(forKey: legacyShareURLKey),
               let url = URL(string: legacy) {
                return url
            }
            return URL(string: Config.fallbackShareURL)
        }
        return nil
    }

    /// While a volume is mounted, record how it is mounted so a later run can
    /// remount it without any hardcoded guess. Local disks are ignored -- diskutil
    /// handles those by name.
    static func rememberShareURL(for mountPoint: String) {
        guard let info = mountPointInfo(mountPoint) else { return }

        let scheme: String
        switch info.fsType {
        case "smbfs":  scheme = "smb"
        case "afpfs":  scheme = "afp"
        case "nfs":    scheme = "nfs"
        case "webdav": scheme = "https"
        default:       return  // Local disk -- nothing to remember.
        }

        // f_mntfromname looks like "//user@host._smb._tcp.local/Motorcycle".
        var from = info.fromName
        while from.hasPrefix("/") { from.removeFirst() }
        guard !from.isEmpty else { return }

        let candidate = "\(scheme)://\(from)"
        guard URL(string: candidate) != nil else { return }

        var stored = UserDefaults.standard.dictionary(forKey: shareURLsKey) as? [String: String] ?? [:]
        guard stored[mountPoint] != candidate else { return }
        stored[mountPoint] = candidate
        UserDefaults.standard.set(stored, forKey: shareURLsKey)
    }

    // MARK: - Private

    private static func waitForMount(_ mountPoint: String, seconds: Int) -> Bool {
        for _ in 0..<(seconds * 2) {
            if isMounted(mountPoint) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return isMounted(mountPoint)
    }

    private struct MountInfo {
        var fsType: String
        var fromName: String
    }

    /// statfs the path and confirm it is the mount point itself.
    private static func mountPointInfo(_ path: String) -> MountInfo? {
        var s = statfs()
        guard statfs(path, &s) == 0 else { return nil }

        let onName = cString(&s.f_mntonname)
        guard onName == path else { return nil }  // A folder *inside* a volume, or a stale dir.

        return MountInfo(fsType: cString(&s.f_fstypename), fromName: cString(&s.f_mntfromname))
    }

    private static func cString<T>(_ tuple: inout T) -> String {
        withUnsafePointer(to: &tuple) { ptr in
            String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
        }
    }

    /// Hide any password that might be embedded in the URL before logging it.
    private static func redacted(_ url: URL) -> String {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              comps.password != nil else { return url.absoluteString }
        comps.password = "***"
        return comps.string ?? url.absoluteString
    }
}
