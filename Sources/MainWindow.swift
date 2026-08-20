import AppKit

/// A view that accepts folders dragged into the window (as opposed to onto the
/// app icon in the Finder, which the AppDelegate handles).
final class DropZoneView: NSView {

    var onDrop: (([URL]) -> Void)?
    private var highlighted = false { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 6, dy: 6)
        let path = NSBezierPath(roundedRect: inset, xRadius: 10, yRadius: 10)

        if highlighted {
            NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
            path.fill()
        }

        path.lineWidth = 2
        path.setLineDash([6, 4], count: 2, phase: 0)
        (highlighted ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).setStroke()
        path.stroke()

        let text = "Drop a folder here"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: highlighted ? NSColor.controlAccentColor : NSColor.secondaryLabelColor,
        ]
        let size = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2,
                              y: bounds.midY - size.height / 2),
                  withAttributes: attrs)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        highlighted = !urls(from: sender).isEmpty
        return highlighted ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { highlighted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { highlighted = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlighted = false
        let dropped = urls(from: sender)
        guard !dropped.isEmpty else { return false }
        onDrop?(dropped)
        return true
    }

    private func urls(from sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                    options: options) as? [URL] ?? []
    }
}

/// The single window: drop zone, controls, and a running log.
final class MainWindowController: NSObject, NSWindowDelegate {

    private let window: NSWindow
    private let dropZone = DropZoneView(frame: .zero)
    private let logView = NSTextView()
    private let statusLabel = NSTextField(labelWithString: "Ready.")
    private let progressBar = NSProgressIndicator()
    private let dryRunCheckbox = NSButton(checkboxWithTitle: "Dry run (preview only, move nothing)",
                                          target: nil, action: nil)
    private let importButton = NSButton()
    private let renameButton = NSButton()

    private let queue = DispatchQueue(label: "com.jimmy.motoimport.work")
    private var busy = false

    private let headerLabel = NSTextField(labelWithString: "")
    private lazy var settingsWindow = SettingsWindowController()

    var onDrop: (([URL]) -> Void)?

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        super.init()

        window.title = "Moto Import"
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("MotoImportMain")
        window.minSize = NSSize(width: 560, height: 380)

        buildLayout()

        NotificationCenter.default.addObserver(
            self, selector: #selector(destinationsChanged),
            name: .destinationsChanged, object: nil)
    }

    @objc private func destinationsChanged() {
        updateHeader()
    }

    private func updateHeader() {
        headerLabel.stringValue =
            "Insta360 files (.insv .insp .lrv .dng) and anything on an Insta360 card "
            + "go to \(Config.insta360Folder).\n"
            + "Everything else goes to \(Config.helmetFolder). "
            + "Files are renamed to 2008-01-05_09-06-16 form; files already named that way are left alone."
    }

    // MARK: - Layout

    private func buildLayout() {
        let content = NSView()
        window.contentView = content

        let header = headerLabel
        updateHeader()
        header.font = .systemFont(ofSize: 11)
        header.textColor = .secondaryLabelColor
        header.lineBreakMode = .byWordWrapping
        header.maximumNumberOfLines = 3

        dropZone.onDrop = { [weak self] urls in self?.onDrop?(urls) }

        importButton.title = "Import Folder…"
        importButton.bezelStyle = .rounded
        importButton.target = self
        importButton.action = #selector(chooseImportFolder)

        renameButton.title = "Rename Only…"
        renameButton.bezelStyle = .rounded
        renameButton.target = self
        renameButton.action = #selector(chooseRenameFolder)

        let revealButton = NSButton(title: "Open Destinations",
                                    target: self, action: #selector(revealDestinations))
        revealButton.bezelStyle = .rounded

        let settingsButton = NSButton(title: "Destinations…",
                                      target: self, action: #selector(showSettings))
        settingsButton.bezelStyle = .rounded

        dryRunCheckbox.state = .off

        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        progressBar.doubleValue = 0
        progressBar.controlSize = .small

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor

        // Log
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.autohidesScrollers = false
        logView.isEditable = false
        logView.isRichText = false
        logView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        logView.autoresizingMask = [.width]
        logView.isVerticallyResizable = true
        logView.textContainer?.widthTracksTextView = true
        scroll.documentView = logView

        let buttonRow = NSStackView(views: [importButton, renameButton, settingsButton, revealButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8

        let stack = NSStackView(views: [header, dropZone, buttonRow, dryRunCheckbox,
                                        progressBar, statusLabel, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),

            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            dropZone.widthAnchor.constraint(equalTo: stack.widthAnchor),
            dropZone.heightAnchor.constraint(equalToConstant: 76),
            progressBar.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualTo: content.heightAnchor, multiplier: 0.35),
        ])
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Logging

    func log(_ line: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let storage = self.logView.textStorage
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: NSColor.labelColor,
            ]
            storage?.append(NSAttributedString(string: line + "\n", attributes: attrs))
            self.logView.scrollToEndOfDocument(nil)
        }
        FileLog.append(line)
    }

    private func setStatus(_ text: String) {
        DispatchQueue.main.async { self.statusLabel.stringValue = text }
    }

    private func setProgress(_ value: Double) {
        DispatchQueue.main.async { self.progressBar.doubleValue = value }
    }

    private func setBusy(_ value: Bool) {
        DispatchQueue.main.async {
            self.busy = value
            self.importButton.isEnabled = !value
            self.renameButton.isEnabled = !value
            self.dryRunCheckbox.isEnabled = !value
        }
    }

    // MARK: - Actions

    @objc private func chooseImportFolder() {
        guard let url = pickFolder(prompt: "Import") else { return }
        onDrop?([url])
    }

    @objc private func chooseRenameFolder() {
        guard let url = pickFolder(prompt: "Rename") else { return }
        runRenameOnly(url)
    }

    @objc func showSettings() {
        settingsWindow.show()
    }

    @objc private func revealDestinations() {
        let destinations = [Config.insta360Folder, Config.helmetFolder]
        queue.async { [weak self] in
            guard let self else { return }
            let roots = Config.requiredVolumeRoots(destinations)
            guard VolumeMounter.ensureMounted(roots, log: { self.log($0) }) else { return }
            DispatchQueue.main.async {
                for path in Set(destinations) {
                    try? FileManager.default.createDirectory(
                        at: URL(fileURLWithPath: path), withIntermediateDirectories: true)
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                }
            }
        }
    }

    private func pickFolder(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        panel.message = prompt == "Rename"
            ? "Choose a folder to rename in place. Files already named like 2015-02-23_19-02-09 are skipped."
            : "Choose a folder to sort and move."
        return panel.runModal() == .OK ? panel.url : nil
    }

    // MARK: - Running work

    func runImport(_ urls: [URL]) {
        guard !busy else { log("Still working on the previous job -- ignoring."); return }
        setBusy(true)
        let dryRun = dryRunCheckbox.state == .on

        queue.async { [weak self] in
            guard let self else { return }
            self.setStatus("Importing …")
            let importer = Importer(options: .init(dryRun: dryRun),
                                    log: { self.log($0) },
                                    progress: { self.setProgress($0) })
            let summary = importer.importDrops(urls)
            self.report(summary, verb: dryRun ? "Dry run finished" : "Import finished")
            self.setBusy(false)
        }
    }

    func runRenameOnly(_ url: URL) {
        guard !busy else { log("Still working on the previous job -- ignoring."); return }
        setBusy(true)
        let dryRun = dryRunCheckbox.state == .on

        queue.async { [weak self] in
            guard let self else { return }
            self.setStatus("Renaming …")
            let importer = Importer(options: .init(dryRun: dryRun),
                                    log: { self.log($0) },
                                    progress: { self.setProgress($0) })
            let summary = importer.renameOnly(in: url)
            self.report(summary, verb: dryRun ? "Dry run finished" : "Rename finished")
            self.setBusy(false)
        }
    }

    private func report(_ s: Importer.Summary, verb: String) {
        var parts: [String] = []
        if s.moved > 0 { parts.append("\(s.moved) moved") }
        if s.renamedInPlace > 0 { parts.append("\(s.renamedInPlace) renamed") }
        if s.skippedAlreadyNamed > 0 { parts.append("\(s.skippedAlreadyNamed) already dated") }
        if s.skippedDuplicate > 0 { parts.append("\(s.skippedDuplicate) duplicate") }
        if s.skippedClutter > 0 { parts.append("\(s.skippedClutter) skipped") }
        if s.failed > 0 { parts.append("\(s.failed) FAILED") }
        if parts.isEmpty { parts.append("nothing to do") }

        let line = "\(verb): " + parts.joined(separator: ", ")
        log("")
        log(line)
        setStatus(line)
        setProgress(1.0)

        if s.failed > 0 {
            for detail in s.failedDetail.prefix(12) { log("   failed: \(detail)") }
            DispatchQueue.main.async { NSSound.beep() }
        }
    }
}

/// Mirrors the window log to ~/Library/Logs/MotoImport.log.
enum FileLog {
    private static let queue = DispatchQueue(label: "com.jimmy.motoimport.filelog")

    static func append(_ line: String) {
        queue.async {
            let url = Config.logFileURL
            guard let data = (line + "\n").data(using: .utf8) else { return }
            let fm = FileManager.default
            if !fm.fileExists(atPath: url.path) {
                try? fm.createDirectory(at: url.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
                try? data.write(to: url)
                return
            }
            guard let handle = try? FileHandle(forWritingTo: url) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        }
    }
}
