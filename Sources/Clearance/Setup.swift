import AppKit
import Providers

@MainActor
enum Setup {
    private static let key = "liveUpdates"

    static var choice: Bool? {
        get { UserDefaults.standard.object(forKey: key) as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func run() {
        let bundle = Bundle.main.bundleURL
        guard bundle.pathExtension == "app" else { return }
        let integrations = Integrations.current
        if !integrations.canConnect && Relocation.isTranslocated(bundle) {
            NSApplication.shared.activate(ignoringOtherApps: true)
            if translocatedAlert().runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
                // The copy opened from Applications takes over. Staying open would leave two menu bar icons.
                exit(0)
            }
            return
        }
        let moving = !integrations.canConnect
        let previous = choice
        if moving && hasInstallation {
            // Replacing a downloaded app must not change the saved live-update preference.
            guard confirmReplacement() else { return }
        } else if previous == nil && !integrations.alreadyConnected {
            NSApplication.shared.activate(ignoringOtherApps: true)
            let result = alert(moving: moving).runModal()
            choice = result == .alertFirstButtonReturn
            guard moving && (result == .alertFirstButtonReturn || result == .alertSecondButtonReturn) else { return }
        } else {
            if previous == nil { choice = true }
            guard moving && choice == true else { return }
        }
        do {
            try Relocation.relaunchFromApplications()
        } catch {
            choice = previous
            NSAlert(error: error).runModal()
        }
    }

    private static var hasInstallation: Bool {
        FileManager.default.fileExists(atPath: Integrations.home.appendingPathComponent("Applications/Clearance.app").path)
    }

    static func confirmReplacement() -> Bool {
        guard hasInstallation else { return true }
        let alert = NSAlert()
        alert.messageText = "Replace Clearance in Applications?"
        alert.informativeText = "Your live update preference will stay the same. A newer copy cannot be replaced by an older one."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        NSApplication.shared.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func translocatedAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Move Clearance to Applications?"
        alert.informativeText = "macOS opened Clearance from a temporary download folder. Drag Clearance.app to Applications in Finder, then open it there to enable live updates."
        alert.addButton(withTitle: "Open Applications")
        alert.addButton(withTitle: "Continue Without Live Updates")
        return alert
    }

    static func alert(moving: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = moving ? "Install Clearance?" : "Turn on live updates?"
        let install = moving ? "Install in your Applications folder. " : ""
        alert.informativeText = install + "Live updates add a command to each CLI’s settings for Claude Code, Codex and Antigravity."
        alert.addButton(withTitle: moving ? "Install with Live Updates" : "Turn On")
        if moving { alert.addButton(withTitle: "Install Only") }
        alert.addButton(withTitle: "Not Now")
        return alert
    }
}
