// Test harness: exercises the same logic files the app uses, from the command line.
// Not part of the app bundle. Build with ./run-tests.sh
import Foundation

var failures = 0

func check(_ actual: String?, _ expected: String?, _ label: String) {
    let a = actual ?? "<nil>"
    let e = expected ?? "<nil>"
    if a == e {
        print("  ok   \(label)  ->  \(a)")
    } else {
        print("  FAIL \(label)  ->  got \(a), expected \(e)")
        failures += 1
    }
}

print("== stampFromName ==")
check(FileNaming.stampFromName("VID_20260623_095928_00_001"), "2026-06-23_09-59-28", "Insta360 VID")
check(FileNaming.stampFromName("LRV_20260623_095928_01_001"), "2026-06-23_09-59-28", "Insta360 LRV")
check(FileNaming.stampFromName("VID_20260804_144602_00_005"), "2026-08-04_14-46-02", "Insta360 afternoon")
check(FileNaming.stampFromName("20260623095928"), "2026-06-23_09-59-28", "bare 14 digits")
check(FileNaming.stampFromName("PXL_20240101_120000123"), "2024-01-01_12-00-00", "Pixel photo")
check(FileNaming.stampFromName("GX010123"), nil, "GoPro name has no date")
check(FileNaming.stampFromName("IMG_1234"), nil, "plain IMG name")
check(FileNaming.stampFromName("99999999_999999"), nil, "digits that are not a date")
check(FileNaming.stampFromName("12345678_20260623_095928"), "2026-06-23_09-59-28",
      "skips a bogus digit run and finds the real one")

print("\n== isAlreadyStamped ==")
let stampedCases: [(String, Bool)] = [
    ("2015-02-23_19-02-09", true),
    ("2008-01-05_09-06-16", true),
    ("2022-11-13_08-24-04", true),
    ("2026-06-23_09-59-28-1", true),
    ("01262016_095002Caution", true),      // legacy MMDDYYYY with a label
    ("04012016_084331-DUCATI", true),
    ("LRV_20260623_095928_01_001", false), // must be renamed
    ("VID_20260623_095928_00_001", false),
    ("20260623_095928", false),            // YYYYMMDD, not legacy -- convert it
    ("GX010123", false),
]
for (name, expected) in stampedCases {
    let got = FileNaming.isAlreadyStamped(name)
    if got == expected {
        print("  ok   \(name)  ->  alreadyStamped=\(got)")
    } else {
        print("  FAIL \(name)  ->  got \(got), expected \(expected)")
        failures += 1
    }
}

print("\n== clutter filter ==")
let clutterCases: [(String, Bool)] = [
    ("fileinfo_list.list", true),
    (".editinfo_list.list", true),
    ("RECRST_IDX1.SUCC", true),
    ("VID_20260602_135546_00_012.insv.thumb440x696", true),
    (".DS_Store", true),
    ("VID_20260623_095928_00_001.insv", false),
    ("LRV_20260623_095928_01_001.lrv", false),
    ("ride.mp4", false),
    ("clip.MOV", false),
]
for (name, expected) in clutterCases {
    let got = Config.isClutter(URL(fileURLWithPath: "/tmp/\(name)"))
    if got == expected {
        print("  ok   \(name)  ->  clutter=\(got)")
    } else {
        print("  FAIL \(name)  ->  got \(got), expected \(expected)")
        failures += 1
    }
}

print("\n== destination routing ==")
let routeCases: [(String, Bool, String)] = [
    ("a.insv", false, Config.insta360Folder),   // camera type wins even off-card
    ("a.lrv",  false, Config.insta360Folder),
    ("a.dng",  false, Config.insta360Folder),
    ("a.insp", false, Config.insta360Folder),
    ("a.mp4",  true,  Config.insta360Folder),   // mp4 sitting on an Insta360 card
    ("a.mp4",  false, Config.helmetFolder),
    ("a.mov",  false, Config.helmetFolder),
    ("a.jpg",  false, Config.helmetFolder),
]
for (name, isInsta, expected) in routeCases {
    let got = Config.destination(for: URL(fileURLWithPath: "/tmp/\(name)"),
                                 sourceIsInsta360: isInsta,
                                 insta360Folder: Config.insta360Folder,
                                 helmetFolder: Config.helmetFolder)
    if got == expected {
        print("  ok   \(name) (instaSource=\(isInsta))  ->  \(URL(fileURLWithPath: got).lastPathComponent)")
    } else {
        print("  FAIL \(name)  ->  got \(got), expected \(expected)")
        failures += 1
    }
}

print("\n== path normalizing ==")
let home = FileManager.default.homeDirectoryForCurrentUser.path
check(Config.normalized("  /Volumes/Disk/Clips/  "), "/Volumes/Disk/Clips", "trims spaces")
check(Config.normalized("/Volumes/Disk/Clips///"), "/Volumes/Disk/Clips", "drops trailing slashes")
check(Config.normalized("~/Movies"), "\(home)/Movies", "expands tilde")
check(Config.normalized(""), nil, "empty means default")
check(Config.normalized("   "), nil, "whitespace means default")
check(Config.normalized("/"), nil, "root is rejected")

print("\n== volume roots ==")
check(Config.volumeRoot(for: "/Volumes/Motorcycle/Insta360"), "/Volumes/Motorcycle", "nested path")
check(Config.volumeRoot(for: "/Volumes/Big Disk/a/b/c"), "/Volumes/Big Disk", "name with a space")
check(Config.volumeRoot(for: "/Volumes/Motorcycle"), "/Volumes/Motorcycle", "volume itself")
check(Config.volumeRoot(for: "\(home)/Movies"), nil, "home folder needs no mount")
check(Config.volumeRoot(for: "/Users/x/y"), nil, "non-volume path")

let roots = Config.requiredVolumeRoots(["/Volumes/A/One", "/Volumes/A/Two", "/Volumes/B/Three",
                                        "\(home)/Four"])
check(roots.joined(separator: ","), "/Volumes/A,/Volumes/B", "de-duplicated, home skipped")

print("\n== configurable destinations round-trip ==")
Config.restoreDefaultDestinations()
check(Config.insta360Folder, Config.defaultInsta360Folder, "starts at the default")
if Config.usingDefaultDestinations {
    print("  ok   usingDefaultDestinations is true")
} else {
    print("  FAIL usingDefaultDestinations should be true")
    failures += 1
}

Config.insta360Folder = "/Volumes/Other/360  "
Config.helmetFolder = "~/Movies/Helmet"
check(Config.insta360Folder, "/Volumes/Other/360", "custom Insta360 path persisted and tidied")
check(Config.helmetFolder, "\(home)/Movies/Helmet", "custom Helmet path expanded")
if !Config.usingDefaultDestinations {
    print("  ok   usingDefaultDestinations is false after a change")
} else {
    print("  FAIL usingDefaultDestinations should be false")
    failures += 1
}

Config.insta360Folder = ""      // Emptying a field restores that default.
check(Config.insta360Folder, Config.defaultInsta360Folder, "empty string restores the default")

Config.restoreDefaultDestinations()
check(Config.helmetFolder, Config.defaultHelmetFolder, "restoreDefaults brings both back")

// ---------------------------------------------------------------------------
// End-to-end: a fake Insta360 card and a fake helmet-cam folder, dry run first
// then a real run into temporary destinations.
// ---------------------------------------------------------------------------
print("\n== end to end ==")

let fm = FileManager.default
let sandbox = URL(fileURLWithPath: "/tmp/motoimport-test", isDirectory: true)
try? fm.removeItem(at: sandbox)

func make(_ path: String, bytes: Int = 16) {
    let url = sandbox.appendingPathComponent(path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data(repeating: 0x41, count: bytes).write(to: url)
}

// An Insta360 card, complete with the housekeeping files that should stay put.
make("Insta360 X5/DCIM/Camera01/VID_20260623_095928_00_001.insv")
make("Insta360 X5/DCIM/Camera01/LRV_20260623_095928_01_001.lrv")
make("Insta360 X5/DCIM/Camera01/VID_20260804_144602_00_005.insv")
make("Insta360 X5/DCIM/Camera01/LRV_20260804_144602_01_005.lrv")
make("Insta360 X5/DCIM/fileinfo_list.list")
make("Insta360 X5/MISC/RECRST_IDX1.SUCC")
make("Insta360 X5/MISC/VID_20260602_135546_00_012.insv.thumb440x696")
make("Insta360 X5/.DS_Store")

// A normal helmet-cam folder.
make("HelmetCam/GX010123.mp4")
make("HelmetCam/2015-02-23_19-02-09.mp4")     // already dated, must keep its name
make("HelmetCam/20260415_181500.mov")         // convertible
make("HelmetCam/notes.txt")

let instaSource = sandbox.appendingPathComponent("Insta360 X5")
let helmetSource = sandbox.appendingPathComponent("HelmetCam")

print("\n-- dry run --")
let dry = Importer(options: .init(dryRun: true), log: { print("   \($0)") }, progress: { _ in })
let drySummary = dry.importDrops([instaSource, helmetSource])
print("   summary: moved=\(drySummary.moved) alreadyDated=\(drySummary.skippedAlreadyNamed) "
      + "clutter=\(drySummary.skippedClutter) failed=\(drySummary.failed)")

// The dry run must not have touched anything.
let stillThere = fm.fileExists(
    atPath: instaSource.appendingPathComponent("DCIM/Camera01/VID_20260623_095928_00_001.insv").path)
if stillThere {
    print("  ok   dry run left the source files alone")
} else {
    print("  FAIL dry run moved files")
    failures += 1
}

print("\n-- rename only --")
let renamer = Importer(options: .init(dryRun: false), log: { print("   \($0)") }, progress: { _ in })
let renameSummary = renamer.renameOnly(in: helmetSource)
print("   summary: renamed=\(renameSummary.renamedInPlace) "
      + "untouched=\(renameSummary.skippedAlreadyNamed) failed=\(renameSummary.failed)")

let after = (try? fm.contentsOfDirectory(atPath: helmetSource.path))?.sorted() ?? []
print("   folder now: \(after.joined(separator: ", "))")

if after.contains("2015-02-23_19-02-09.mp4") {
    print("  ok   already-dated file was left alone")
} else {
    print("  FAIL already-dated file was renamed")
    failures += 1
}
if after.contains("2026-04-15_18-15-00.mov") {
    print("  ok   20260415_181500.mov -> 2026-04-15_18-15-00.mov")
} else {
    print("  FAIL embedded-date file was not renamed correctly")
    failures += 1
}
if after.contains(where: { $0.hasSuffix(".mp4") && $0 != "2015-02-23_19-02-09.mp4" }) {
    print("  ok   GX010123.mp4 was renamed from its creation date")
} else {
    print("  FAIL GX010123.mp4 was not renamed")
    failures += 1
}
if after.contains("notes.txt") {
    print("  ok   notes.txt kept its name (not a media file)")
} else {
    print("  FAIL notes.txt was date-stamped")
    failures += 1
}

print("\n-- custom destinations (real move, all inside /tmp) --")
let customInsta = sandbox.appendingPathComponent("dest-360").path
let customHelmet = sandbox.appendingPathComponent("dest-helmet").path

// Fresh sources, since the rename-only pass above consumed HelmetCam's names.
make("Card2/DCIM/VID_20260901_070000_00_001.insv")
make("Card2/DCIM/LRV_20260901_070000_01_001.lrv")
make("Card2/DCIM/RECRST_IDX0.SUCC")
make("Cam2/20260902_081500.mp4")

let customOpts = Importer.Options(dryRun: false,
                                  insta360Folder: customInsta,
                                  helmetFolder: customHelmet)
let customRun = Importer(options: customOpts, log: { print("   \($0)") }, progress: { _ in })
let customSummary = customRun.importDrops([sandbox.appendingPathComponent("Card2"),
                                           sandbox.appendingPathComponent("Cam2")])
print("   summary: moved=\(customSummary.moved) clutter=\(customSummary.skippedClutter) "
      + "failed=\(customSummary.failed)")

let instaLanded = ((try? fm.contentsOfDirectory(atPath: customInsta)) ?? []).sorted()
let helmetLanded = ((try? fm.contentsOfDirectory(atPath: customHelmet)) ?? []).sorted()
print("   dest-360:    \(instaLanded.joined(separator: ", "))")
print("   dest-helmet: \(helmetLanded.joined(separator: ", "))")

if instaLanded == ["2026-09-01_07-00-00.insv", "2026-09-01_07-00-00.lrv"] {
    print("  ok   Insta360 files landed in the custom Insta360 folder, renamed")
} else {
    print("  FAIL wrong contents in the custom Insta360 folder")
    failures += 1
}
if helmetLanded == ["2026-09-02_08-15-00.mp4"] {
    print("  ok   the mp4 landed in the custom Helmet folder, renamed")
} else {
    print("  FAIL wrong contents in the custom Helmet folder")
    failures += 1
}
if customSummary.failed == 0 && customSummary.skippedClutter == 1 {
    print("  ok   the .SUCC clutter file stayed behind")
} else {
    print("  FAIL clutter handling wrong with custom destinations")
    failures += 1
}

print("\n-- refuses a custom destination folder too --")
make("dest-helmet/keep-me.mp4")
let guardCustom = Importer(options: customOpts, log: { print("   \($0)") }, progress: { _ in })
let guardCustomSummary = guardCustom.importDrops([URL(fileURLWithPath: customHelmet)])
if guardCustomSummary.failed == 1 && guardCustomSummary.moved == 0 {
    print("  ok   dropping the custom Helmet folder was refused")
} else {
    print("  FAIL custom destination folder was not refused")
    failures += 1
}

print("\n-- refuses the default destination folders --")
let guardRun = Importer(options: .init(dryRun: true), log: { print("   \($0)") }, progress: { _ in })
let guardSummary = guardRun.importDrops([URL(fileURLWithPath: Config.helmetFolder)])
if guardSummary.failed == 1 && guardSummary.moved == 0 {
    print("  ok   dropping the Helmet folder itself was refused")
} else {
    print("  FAIL destination folder was not refused "
          + "(failed=\(guardSummary.failed) moved=\(guardSummary.moved))")
    failures += 1
}

print("\n== \(failures == 0 ? "ALL PASSED" : "\(failures) FAILURE(S)") ==")
exit(failures == 0 ? 0 : 1)
