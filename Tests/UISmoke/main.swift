// UI smoke test: builds the real windows and inspects the resulting view
// hierarchy. Catches AppKit-level mistakes (bad NSGridView use, broken
// constraints, fields not reflecting Config) that the logic tests cannot see.
// Runs offscreen as an accessory app, so nothing appears on screen.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

var failures = 0

func fail(_ message: String) {
    print("  FAIL \(message)")
    failures += 1
}

func ok(_ message: String) {
    print("  ok   \(message)")
}

/// Every string shown by a label, text field or button in this hierarchy.
func visibleStrings(_ view: NSView) -> [String] {
    var found: [String] = []
    if let field = view as? NSTextField { found.append(field.stringValue) }
    if let button = view as? NSButton { found.append(button.title) }
    for sub in view.subviews { found.append(contentsOf: visibleStrings(sub)) }
    return found
}

func allViews(_ view: NSView) -> [NSView] {
    view.subviews.reduce([view]) { $0 + allViews($1) }
}

/// The editable text field currently showing this exact string.
func editableField(showing text: String, in view: NSView) -> NSTextField? {
    allViews(view).compactMap { $0 as? NSTextField }
        .first { $0.isEditable && $0.stringValue == text }
}

func label(showing text: String, in view: NSView) -> NSTextField? {
    allViews(view).compactMap { $0 as? NSTextField }
        .first { !$0.isEditable && $0.stringValue == text }
}

func button(titled title: String, in view: NSView) -> NSButton? {
    allViews(view).compactMap { $0 as? NSButton }.first { $0.title == title }
}

func window(titled title: String) -> NSWindow? {
    NSApp.windows.first { $0.title == title }
}

// Use recognisable custom paths so we can prove the UI reads them from Config
// rather than showing the hardcoded defaults.
let testInsta = "/Volumes/UITest/ThreeSixty"
let testHelmet = "/Volumes/UITest/Lids"
Config.insta360Folder = testInsta
Config.helmetFolder = testHelmet

print("== settings window ==")
let settings = SettingsWindowController()
settings.show()

guard let settingsWindow = window(titled: "Destinations") else {
    print("  FAIL the Destinations window was never created")
    exit(1)
}
settingsWindow.contentView?.layoutSubtreeIfNeeded()
let settingsStrings = visibleStrings(settingsWindow.contentView!)

if settingsStrings.contains(testInsta) {
    ok("the Insta360 field shows the configured path")
} else {
    fail("the Insta360 field does not show \(testInsta) — saw \(settingsStrings)")
}
if settingsStrings.contains(testHelmet) {
    ok("the Helmet field shows the configured path")
} else {
    fail("the Helmet field does not show \(testHelmet)")
}
for expected in ["Choose…", "Restore Defaults", "Done"] {
    if settingsStrings.contains(expected) {
        ok("the \(expected) control is present")
    } else {
        fail("the \(expected) control is missing")
    }
}
// Both destinations are on an unmounted volume, so both status lines should say so.
if settingsStrings.filter({ $0.contains("is not mounted right now") }).count == 2 {
    ok("both rows report their volume as not mounted")
} else {
    fail("expected two 'not mounted' status lines")
}
if settingsWindow.contentView!.frame.height > 100 {
    ok("the window laid out with a sensible height (\(Int(settingsWindow.contentView!.frame.height))pt)")
} else {
    fail("the window collapsed — height \(settingsWindow.contentView!.frame.height)")
}

// Regression guard: the path fields were once collapsing to ~60pt because the
// label column soaked up all the spare width.
print("\n== settings window geometry ==")
let root = settingsWindow.contentView!
for (name, path) in [("Insta360", testInsta), ("Helmet", testHelmet)] {
    guard let field = editableField(showing: path, in: root) else {
        fail("could not find the \(name) path field")
        continue
    }
    let width = field.frame.width
    if width >= 300 {
        ok("the \(name) field is \(Int(width))pt wide")
    } else {
        fail("the \(name) field is only \(Int(width))pt wide — expected at least 300")
    }

    // It should be the widest thing in its row, not the label.
    if let labelView = label(showing: name == "Insta360" ? "Insta360 files:" : "Everything else:",
                             in: root) {
        if width > labelView.frame.width * 2 {
            ok("the \(name) field (\(Int(width))pt) is much wider than its label "
               + "(\(Int(labelView.frame.width))pt)")
        } else {
            fail("the \(name) label (\(Int(labelView.frame.width))pt) is crowding out the "
                 + "field (\(Int(width))pt)")
        }
    }

    // A full NAS path has to be readable without scrolling.
    let sample = "/Volumes/Motorcycle/Insta360"
    let needed = (sample as NSString)
        .size(withAttributes: [.font: field.font ?? NSFont.systemFont(ofSize: 11)]).width
    if width >= needed {
        ok("a default-length path (\(Int(needed))pt) fits in the \(name) field")
    } else {
        fail("a default-length path needs \(Int(needed))pt but the \(name) field is \(Int(width))pt")
    }
}

if let choose = button(titled: "Choose…", in: root) {
    let field = editableField(showing: testInsta, in: root)!
    if choose.frame.minX >= field.frame.maxX - 1 {
        ok("the Choose… button sits to the right of the field, not overlapping it")
    } else {
        fail("the Choose… button overlaps the field")
    }
    if choose.frame.maxX <= root.frame.width {
        ok("the Choose… button is inside the window")
    } else {
        fail("the Choose… button is clipped off the right edge")
    }
}

// Both rows must line up, and each label must actually get the width it asked for
// (a mismatch means a broken constraint).
if let instaField = editableField(showing: testInsta, in: root),
   let helmetFieldView = editableField(showing: testHelmet, in: root) {
    let a = instaField.superview!.convert(instaField.frame.origin, to: root).x
    let b = helmetFieldView.superview!.convert(helmetFieldView.frame.origin, to: root).x
    if abs(a - b) < 0.5 {
        ok("both path fields start at the same x (\(Int(a))pt)")
    } else {
        fail("the two path fields are misaligned: \(a) vs \(b)")
    }
    if abs(instaField.frame.width - helmetFieldView.frame.width) < 0.5 {
        ok("both path fields are the same width")
    } else {
        fail("the two path fields differ in width")
    }
}

for text in ["Insta360 files:", "Everything else:"] {
    guard let labelView = label(showing: text, in: root) else { continue }
    let intrinsic = labelView.intrinsicContentSize.width
    if labelView.frame.width >= intrinsic - 0.5 {
        ok("\"\(text)\" is not truncated (\(Int(labelView.frame.width))pt "
           + "for \(Int(intrinsic))pt of text)")
    } else {
        fail("\"\(text)\" is truncated: \(labelView.frame.width)pt for \(intrinsic)pt of text")
    }
}

print("\n== main window ==")
let main = MainWindowController()
main.show()

guard let mainWindow = window(titled: "Moto Import") else {
    print("  FAIL the main window was never created")
    exit(1)
}
mainWindow.contentView?.layoutSubtreeIfNeeded()
let mainStrings = visibleStrings(mainWindow.contentView!)

for expected in ["Import Folder…", "Rename Only…", "Destinations…", "Open Destinations"] {
    if mainStrings.contains(expected) {
        ok("the \(expected) button is present")
    } else {
        fail("the \(expected) button is missing")
    }
}
if mainStrings.contains(where: { $0.contains(testInsta) && $0.contains(testHelmet) }) {
    ok("the header summarises both configured destinations")
} else {
    fail("the header does not mention both configured destinations")
}

print("\n== header follows a settings change ==")
Config.insta360Folder = "/Volumes/UITest/Changed"
NotificationCenter.default.post(name: .destinationsChanged, object: nil)
mainWindow.contentView?.layoutSubtreeIfNeeded()

if visibleStrings(mainWindow.contentView!).contains(where: { $0.contains("/Volumes/UITest/Changed") }) {
    ok("the header updated after the destinationsChanged notification")
} else {
    fail("the header did not follow the settings change")
}

Config.restoreDefaultDestinations()
print("\n== \(failures == 0 ? "ALL PASSED" : "\(failures) FAILURE(S)") ==")
exit(failures == 0 ? 0 : 1)
