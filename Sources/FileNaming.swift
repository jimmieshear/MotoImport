import Foundation

/// Turns whatever the camera called a file into `2008-01-05_09-06-16`.
enum FileNaming {

    static let targetFormat = "yyyy-MM-dd_HH-mm-ss"

    /// How a file's timestamp was determined, for the log.
    enum Source: CustomStringConvertible {
        case alreadyStamped
        case embeddedInName
        case creationDate
        case modificationDate

        var description: String {
            switch self {
            case .alreadyStamped:    return "already dated"
            case .embeddedInName:    return "from filename"
            case .creationDate:      return "from creation date"
            case .modificationDate:  return "from modified date"
            }
        }
    }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = targetFormat
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        return f
    }()

    /// `2015-02-23_19-02-09.mp4` -- leave these alone.
    private static let stampedRegex = try! NSRegularExpression(
        pattern: "^\\d{4}-\\d{2}-\\d{2}_\\d{2}-\\d{2}-\\d{2}")

    /// `01262016_095002Caution.mp4` -- an older MMDDYYYY naming with a hand-written
    /// label on the end. Already carries a date, and the label is worth keeping, so
    /// these are left alone too.
    private static let legacyStampedRegex = try! NSRegularExpression(
        pattern: "^(\\d{2})(\\d{2})(\\d{4})_\\d{6}")

    /// `VID_20260623_095928_00_001.insv`, `LRV_20260623_095928_01_001.lrv`,
    /// `20260623095928.mp4`, `PXL_20240101_120000123.jpg` ...
    private static let embeddedRegex = try! NSRegularExpression(
        pattern: "(?<![0-9])(\\d{4})(\\d{2})(\\d{2})[_\\-T]?(\\d{2})(\\d{2})(\\d{2})")

    // MARK: - Public

    /// True when the name already carries a date and should be left as-is.
    static func isAlreadyStamped(_ name: String) -> Bool {
        let range = NSRange(name.startIndex..., in: name)
        if stampedRegex.firstMatch(in: name, range: range) != nil { return true }
        if let m = legacyStampedRegex.firstMatch(in: name, range: range) {
            // Only treat as a legacy stamp if it really looks like MMDDYYYY, so
            // that a genuine 20260623_095928 still gets converted.
            let month = Int(group(m, 1, in: name)) ?? 0
            let day = Int(group(m, 2, in: name)) ?? 0
            let year = Int(group(m, 3, in: name)) ?? 0
            if (1...12).contains(month), (1...31).contains(day), (1900...2999).contains(year) {
                return true
            }
        }
        return false
    }

    /// The stamp a file *should* have, plus where that stamp came from.
    /// Returns nil only if the name is already stamped (nothing to do).
    static func newStamp(for url: URL) -> (stamp: String, source: Source)? {
        let name = url.deletingPathExtension().lastPathComponent

        if isAlreadyStamped(name) { return nil }

        if let stamp = stampFromName(name) {
            return (stamp, .embeddedInName)
        }

        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        if let created = values?.creationDate, created.timeIntervalSince1970 > 0 {
            return (stampFormatter.string(from: created), .creationDate)
        }
        if let modified = values?.contentModificationDate {
            return (stampFormatter.string(from: modified), .modificationDate)
        }
        return nil
    }

    /// Pulls a YYYYMMDD + HHMMSS run of digits out of a filename and reformats it.
    ///
    /// Deliberately a pure string transform rather than a Date round-trip: the digits
    /// are already the camera's local wall-clock time, and parsing them into a Date
    /// would shift them if the Mac's time zone differs from where the ride happened.
    static func stampFromName(_ name: String) -> String? {
        let range = NSRange(name.startIndex..., in: name)
        var searchStart = 0

        while searchStart < range.length {
            let searchRange = NSRange(location: searchStart, length: range.length - searchStart)
            guard let m = embeddedRegex.firstMatch(in: name, range: searchRange) else { return nil }

            let year = group(m, 1, in: name)
            let month = group(m, 2, in: name)
            let day = group(m, 3, in: name)
            let hour = group(m, 4, in: name)
            let minute = group(m, 5, in: name)
            let second = group(m, 6, in: name)

            if isPlausible(year: year, month: month, day: day,
                           hour: hour, minute: minute, second: second) {
                return "\(year)-\(month)-\(day)_\(hour)-\(minute)-\(second)"
            }
            // Not a real date -- step past this match and keep looking.
            searchStart = m.range.location + 1
        }
        return nil
    }

    // MARK: - Private

    private static func isPlausible(year: String, month: String, day: String,
                                   hour: String, minute: String, second: String) -> Bool {
        guard let y = Int(year), let mo = Int(month), let d = Int(day),
              let h = Int(hour), let mi = Int(minute), let s = Int(second)
        else { return false }
        return (1990...2099).contains(y)
            && (1...12).contains(mo)
            && (1...31).contains(d)
            && (0...23).contains(h)
            && (0...59).contains(mi)
            && (0...60).contains(s)
    }

    private static func group(_ match: NSTextCheckingResult, _ index: Int, in string: String) -> String {
        guard let r = Range(match.range(at: index), in: string) else { return "" }
        return String(string[r])
    }
}
