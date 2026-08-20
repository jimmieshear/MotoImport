import AppKit

extension Notification.Name {
    /// Posted whenever the destination folders change, so the main window can
    /// refresh the summary line it shows.
    static let destinationsChanged = Notification.Name("MotoImportDestinationsChanged")
}

/// A small sheet-less settings window for the two destination folders.
final class SettingsWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {

    private let window: NSWindow
    private let insta360Field = NSTextField()
    private let helmetField = NSTextField()
    private let insta360Status = NSTextField(labelWithString: "")
    private let helmetStatus = NSTextField(labelWithString: "")

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 250),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        super.init()

        window.title = "Destinations"
        window.delegate = self
        window.isReleasedWhenClosed = false
        buildLayout()
        refresh()
    }

    func show() {
        refresh()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Layout

    private func buildLayout() {
        let content = NSView()
        window.contentView = content

        for field in [insta360Field, helmetField] {
            field.delegate = self
            field.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            field.lineBreakMode = .byTruncatingHead
            field.target = self
            field.action = #selector(fieldCommitted)
        }
        for label in [insta360Status, helmetStatus] {
            label.font = .systemFont(ofSize: 10)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
            // Long status text must not be able to widen the window.
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        }

        let insta360Row = destinationRow(labelled: Self.insta360LabelText,
                                         field: insta360Field,
                                         status: insta360Status,
                                         browseAction: #selector(chooseInsta360))
        let helmetRow = destinationRow(labelled: Self.helmetLabelText,
                                       field: helmetField,
                                       status: helmetStatus,
                                       browseAction: #selector(chooseHelmet))

        let note = NSTextField(wrappingLabelWithString:
            "Both folders are created if they do not exist yet. If a folder lives on a "
            + "volume that is not mounted, Moto Import mounts it at import time — network "
            + "shares from their saved connection, local disks by volume name.\n"
            + "Leave a field empty to go back to its default.")
        note.font = .systemFont(ofSize: 10)
        note.textColor = .secondaryLabelColor

        let restore = NSButton(title: "Restore Defaults", target: self,
                               action: #selector(restoreDefaults))
        restore.bezelStyle = .rounded

        let done = NSButton(title: "Done", target: self, action: #selector(closeWindow))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)

        let buttonRow = NSStackView(views: [restore, spacer, done])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8

        let stack = NSStackView(views: [insta360Row, helmetRow, note, buttonRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18),
            insta360Row.widthAnchor.constraint(equalTo: stack.widthAnchor),
            helmetRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            note.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttonRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        // Size the window to whatever the content actually needs, so nothing clips.
        window.setContentSize(NSSize(width: Self.windowWidth, height: 400))
        content.layoutSubtreeIfNeeded()
        window.setContentSize(NSSize(width: Self.windowWidth,
                                     height: stack.fittingSize.height + 36))
    }

    private static let labelFont = NSFont.systemFont(ofSize: 12)
    private static let insta360LabelText = "Insta360 files:"
    private static let helmetLabelText = "Everything else:"

    /// Wide enough for the longer of the two labels, so pinning both to it cannot
    /// fight their intrinsic width.
    private static let labelWidth: CGFloat = {
        let widest = [insta360LabelText, helmetLabelText]
            .map { ($0 as NSString).size(withAttributes: [.font: labelFont]).width }
            .max() ?? 110
        return ceil(widest) + 4
    }()

    private static let minFieldWidth: CGFloat = 300
    private static let windowWidth: CGFloat = 660

    /// One destination: a right-aligned label, a path field that soaks up all the
    /// spare width, a Choose… button, and a status line indented under the field.
    private func destinationRow(labelled text: String, field: NSTextField,
                                status: NSTextField, browseAction: Selector) -> NSView {
        let label = rightLabel(text)
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)

        let browse = NSButton(title: "Choose…", target: self, action: browseAction)
        browse.bezelStyle = .rounded
        browse.setContentHuggingPriority(.required, for: .horizontal)
        browse.setContentCompressionResistancePriority(.required, for: .horizontal)

        // The field is the only view in the row that wants to grow, so all the
        // slack lands here rather than in the label column.
        field.setContentHuggingPriority(.init(1), for: .horizontal)
        field.setContentCompressionResistancePriority(.init(100), for: .horizontal)

        let topRow = NSStackView(views: [label, field, browse])
        topRow.orientation = .horizontal
        topRow.spacing = 8
        topRow.alignment = .centerY
        topRow.distribution = .fill

        let indent = NSView()
        indent.translatesAutoresizingMaskIntoConstraints = false

        let statusRow = NSStackView(views: [indent, status])
        statusRow.orientation = .horizontal
        statusRow.spacing = 8

        let row = NSStackView(views: [topRow, statusRow])
        row.orientation = .vertical
        row.alignment = .leading
        row.spacing = 5

        NSLayoutConstraint.activate([
            label.widthAnchor.constraint(equalToConstant: Self.labelWidth),
            indent.widthAnchor.constraint(equalToConstant: Self.labelWidth),
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minFieldWidth),
            topRow.widthAnchor.constraint(equalTo: row.widthAnchor),
            statusRow.widthAnchor.constraint(equalTo: row.widthAnchor),
        ])
        return row
    }

    private func rightLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        label.font = Self.labelFont
        return label
    }

    // MARK: - Reading and writing the settings

    private func refresh() {
        insta360Field.stringValue = Config.insta360Folder
        helmetField.stringValue = Config.helmetFolder
        insta360Status.stringValue = status(for: Config.insta360Folder)
        helmetStatus.stringValue = status(for: Config.helmetFolder)
    }

    /// A one-line description of how ready this path is to be written to.
    private func status(for path: String) -> String {
        if let root = Config.volumeRoot(for: path), !VolumeMounter.isMounted(root) {
            let name = URL(fileURLWithPath: root).lastPathComponent
            let how = VolumeMounter.shareURL(for: root) != nil
                ? "will be mounted from its saved connection"
                : "will be mounted by name"
            return "\(name) is not mounted right now — it \(how) at import time."
        }
        if FileManager.default.fileExists(atPath: path) {
            return "Ready."
        }
        return "Does not exist yet — it will be created on the first import."
    }

    private func commit() {
        Config.insta360Folder = insta360Field.stringValue
        Config.helmetFolder = helmetField.stringValue
        refresh()  // Snaps an emptied field back to its default.
        NotificationCenter.default.post(name: .destinationsChanged, object: nil)
    }

    // MARK: - Actions

    @objc private func fieldCommitted() { commit() }

    func controlTextDidEndEditing(_ notification: Notification) { commit() }

    @objc private func chooseInsta360() { choose(into: insta360Field) }
    @objc private func chooseHelmet() { choose(into: helmetField) }

    private func choose(into field: NSTextField) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use Folder"
        panel.message = "Choose a destination folder."
        if let current = Config.normalized(field.stringValue),
           FileManager.default.fileExists(atPath: current) {
            panel.directoryURL = URL(fileURLWithPath: current)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        field.stringValue = url.path
        commit()
    }

    @objc private func restoreDefaults() {
        Config.restoreDefaultDestinations()
        refresh()
        NotificationCenter.default.post(name: .destinationsChanged, object: nil)
    }

    @objc private func closeWindow() {
        commit()
        window.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        commit()
        return true
    }
}
