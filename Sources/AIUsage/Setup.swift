import AppKit
import Providers

/// The first launch asks once before the app moves itself or changes any CLI settings.
@MainActor
enum Setup {
    private static let key = "liveUpdates"

    /// What the person chose, or nil until they have.
    static var choice: Bool? {
        get { UserDefaults.standard.object(forKey: key) as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Settles the choice, then puts a copy opened from elsewhere into Applications.
    static func run() {
        // A bare executable has nowhere to move and nothing the CLIs could call.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let integrations = Integrations.current
        if choice == nil {
            // An app installed from source is already in place and connected: that was the choice.
            choice = integrations.canConnect && !integrations.pending
                ? true : ask(moving: !integrations.canConnect)
        }
        if choice == true { Relocation.relaunchFromApplications() }
    }

    static func alert(moving: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Turn on live updates?"
        alert.informativeText = (moving ? "AI Usage will move to your Applications folder and add" : "AI Usage will add")
            + " one command each to your Claude Code, Codex and Antigravity settings, so readings update"
            + " as you work. You can turn this off in Settings."
        alert.addButton(withTitle: "Turn On")
        alert.addButton(withTitle: "Not Now")
        return alert
    }

    private static func ask(moving: Bool) -> Bool {
        NSApplication.shared.activate(ignoringOtherApps: true)
        return alert(moving: moving).runModal() == .alertFirstButtonReturn
    }
}
