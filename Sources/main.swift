import AppKit

// Hand-rolled entry point: no storyboard, no NSPrincipalClass, so everything is
// wired up explicitly here. `delegate` is a global, which keeps it alive.
let app = NSApplication.shared
let delegate = AppDelegate()

app.delegate = delegate
app.setActivationPolicy(.regular)
app.mainMenu = buildMainMenu()
app.run()
