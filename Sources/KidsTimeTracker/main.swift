import AppKit

// Only one copy may run. launchd (KeepAlive) and a manual launch could otherwise
// both start us. Exiting with 0 tells launchd not to relaunch this duplicate.
if let bundleID = Bundle.main.bundleIdentifier {
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    if !others.isEmpty { exit(0) }
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)   // no Dock icon, no menu bar
app.run()
