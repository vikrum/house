import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let reader = Reader()
    app.setActivationPolicy(.regular)
    app.delegate = reader
    withExtendedLifetime(reader) { app.run() }
}
