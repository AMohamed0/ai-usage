import AppKit
import SwiftUI
import ServiceManagement
import UsageCore
import Providers

@MainActor
struct UsageApp: App {
    private let monitor = Monitor()

    var body: some Scene {
        MenuBarExtra("Clearance", systemImage: "gauge.medium") {
            Panel(monitor: monitor)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class Monitor: ObservableObject {
    @Published var readings: [Provider: Snapshot] = [:]
    @Published var failures: [Provider: String] = [:]
    @Published var busy: Set<Provider> = []
    @Published var now = Date()
    @Published private(set) var liveUpdates: Bool
    @Published private(set) var updatingSettings = false
    @Published private(set) var settingsError: String?
    private let cleanupKey = "pendingDisconnect"
    var canConnect: Bool
    private let integrations = Integrations.current
    private let integrationQueue = DispatchQueue(label: "local.clearance.menubar.integrations", qos: .utility)
    private let cache = Cache()
    private let active: Bool
    private var uiTimer: Timer?
    private var fallbackTimers: [Provider: Timer] = [:]
    private var observers: [NSObjectProtocol] = []
    private var cacheCoalesceTasks: [Provider: Task<Void, Never>] = [:]
    private var codexCoalesceTask: Task<Void, Never>?
    private var pendingCodexRefresh = false
    private let fallbackInterval: TimeInterval = 300

    init(active: Bool = true, liveUpdates: Bool? = nil) {
        self.active = active
        self.liveUpdates = liveUpdates ?? Setup.choice ?? false
        canConnect = integrations.canConnect
        guard active else { return }
        if self.liveUpdates {
            connect(true)
        } else if UserDefaults.standard.bool(forKey: cleanupKey) {
            connect(false)
        }
        for provider in Provider.allCases { readings[provider] = cache.load(provider) }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                // The network is rarely ready the moment the Mac wakes.
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                self?.refresh()
            }
        })
        // The panel is this app's only window that takes key status. Its onAppear runs on
        // the first opening only, so opening and closing are tracked through key status.
        for (name, opened) in [(NSWindow.didBecomeKeyNotification, true), (NSWindow.didResignKeyNotification, false)] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in opened ? self?.panelOpened() : self?.panelClosed() }
            })
        }
        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(
            forName: Signals.codexRefresh, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.handleCodexSignal() }
        })
        for (name, provider) in [(Signals.claudeUpdated, Provider.claude), (Signals.antigravityUpdated, .antigravity)] {
            observers.append(distributed.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.handleCacheSignal(provider) }
            })
        }
        scheduleFallback(for: .codex)
        scheduleFallback(for: .antigravity)
        refresh()
    }

    func setLiveUpdates(_ enabled: Bool) {
        guard active, !updatingSettings else { return }
        if enabled && !canConnect {
            if Relocation.isTranslocated(Bundle.main.bundleURL) {
                settingsError = Relocation.Failure.translocated.errorDescription
                return
            }
            guard Setup.confirmReplacement() else { return }
            let previous = Setup.choice
            Setup.choice = true
            do {
                try Relocation.relaunchFromApplications(allowReopened: true)
                settingsError = "Open Clearance from Applications to connect the CLIs."
            } catch {
                settingsError = error.localizedDescription
            }
            Setup.choice = previous
            return
        }
        // Record the opt-out before touching disk so an interruption can be retried on launch.
        UserDefaults.standard.set(!enabled, forKey: cleanupKey)
        Setup.choice = enabled
        connect(enabled)
    }

    func retrySettings() {
        if UserDefaults.standard.bool(forKey: cleanupKey) {
            connect(false)
        } else {
            setLiveUpdates(true)
        }
    }

    private func connect(_ enabled: Bool) {
        guard active, canConnect || !enabled else { return }
        updatingSettings = true
        settingsError = nil
        let integrations = integrations
        integrationQueue.async { [weak self] in
            let report = enabled ? integrations.connect() : integrations.disconnect()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updatingSettings = false
                if report.failed {
                    // A failed opt-out can leave hooks running. Keep the switch on until cleanup succeeds.
                    self.liveUpdates = !enabled || report.hasConnectedCLI
                    let status = enabled ? "Setup incomplete." : "Some commands may still be active."
                    self.settingsError = ([status] + report.errors).joined(separator: " ")
                } else {
                    self.liveUpdates = enabled
                    UserDefaults.standard.removeObject(forKey: self.cleanupKey)
                }
            }
        }
    }

    /// Catches up on anything missed while closed, then keeps countdowns moving while open.
    private func panelOpened() {
        // With keyboard navigation on, macOS would otherwise ring the first control on every opening.
        NSApp.keyWindow?.makeFirstResponder(nil)
        now = Date()
        for provider in Provider.allCases { reloadCache(provider) }
        for provider in [Provider.codex, .antigravity]
        where readings[provider].map({ now.timeIntervalSince($0.at) > 60 }) ?? true {
            refresh(provider)
        }
        uiTimer?.invalidate()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.now = Date() }
        }
    }

    private func panelClosed() {
        uiTimer?.invalidate()
        uiTimer = nil
    }

    func refresh() {
        guard active else { return }
        now = Date()
        reloadCache(.claude)
        reloadCache(.antigravity)
        refresh(.codex)
        refresh(.antigravity)
    }

    private func handleCacheSignal(_ provider: Provider) {
        guard active else { return }
        cacheCoalesceTasks[provider]?.cancel()
        cacheCoalesceTasks[provider] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.reloadCache(provider)
        }
    }

    private func handleCodexSignal() {
        guard active else { return }
        codexCoalesceTask?.cancel()
        codexCoalesceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.busy.contains(.codex) {
                self.pendingCodexRefresh = true
            } else {
                self.refresh(.codex)
            }
        }
    }

    private func reloadCache(_ provider: Provider) {
        guard let saved = cache.load(provider) else { return }
        if let current = readings[provider] {
            guard saved.at >= current.at else { return }
            let isFresher = saved.at > current.at
            if isFresher || saved != current {
                readings[provider] = saved
                if isFresher { failures[provider] = nil }
                now = Date()
            }
        } else {
            readings[provider] = saved
            failures[provider] = nil
            now = Date()
        }
    }

    private func scheduleFallback(for provider: Provider) {
        fallbackTimers[provider]?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: fallbackInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh(provider) }
        }
        timer.tolerance = 30
        fallbackTimers[provider] = timer
    }

    private func refresh(_ provider: Provider) {
        guard active, provider != .claude, !busy.contains(provider) else { return }
        busy.insert(provider)
        failures[provider] = nil
        now = Date()
        Task {
            defer {
                busy.remove(provider)
                scheduleFallback(for: provider)
                if provider == .codex && pendingCodexRefresh {
                    pendingCodexRefresh = false
                    handleCodexSignal()
                }
            }
            do {
                let value = try await Task.detached(priority: .utility) {
                    try Commands().read(provider)
                }.value
                do {
                    // A status line capture may have stored something newer in the meantime.
                    let saved = try cache.save(value, for: provider)
                    readings[provider] = saved ? value : cache.load(provider) ?? value
                    failures[provider] = nil
                } catch {
                    readings[provider] = value
                    failures[provider] = "Couldn’t save the latest reading."
                }
                now = Date()
            } catch {
                failures[provider] = Self.message(for: error, provider: provider)
                now = Date()
            }
        }
    }

    static func message(for error: Error, provider: Provider) -> String {
        let name = provider == .codex ? "codex" : "agy"
        switch error {
        case ReadError.missingTool: return "Install \(name) to check this allowance."
        case ReadError.timedOut: return "Request timed out. Try refreshing."
        case ReadError.signIn: return "Sign in with \(name) login."
        case is DecodingError, ReadError.invalid: return "Unrecognized response. Check your \(name) version."
        default: return provider == .codex
            ? "Couldn’t read limits. Check /status in Codex."
            : "Couldn’t read limits. Check agy usage."
        }
    }
}

struct Panel: View {
    @ObservedObject var monitor: Monitor
    @State var settings = false
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Clearance").font(.title3.bold())
                Spacer()
                Button { monitor.refresh() } label: {
                    Image(systemName: "arrow.clockwise").frame(height: 22)
                }
                .buttonStyle(PanelButton())
                .disabled(monitor.busy.isSuperset(of: [.codex, .antigravity]))
                .help("Refresh Codex and Antigravity and reload cached readings")
                .accessibilityLabel("Refresh usage")
                .keyboardShortcut("r")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            HStack(spacing: 8) {
                Text("Window")
                Spacer()
                Text("Remaining")
                Text("Reset").frame(width: 68, alignment: .trailing)
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .padding(.horizontal, 16).padding(.top, 10)
            usageList
            Divider()
            if settings {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Open at login", isOn: Binding(get: { login }, set: setLogin))
                    if let loginError { Text(loginError).foregroundStyle(.secondary) }
                    Toggle("Live updates", isOn: Binding(get: { monitor.liveUpdates && monitor.canConnect },
                                                         set: monitor.setLiveUpdates))
                        .disabled(monitor.updatingSettings)
                    if let error = monitor.settingsError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Retry", action: monitor.retrySettings)
                    } else {
                        Text(monitor.canConnect
                             ? "Connects Claude Code, Codex and Antigravity. Approve the hook when Codex asks. "
                                + "Codex and Antigravity also refresh every 5 minutes."
                             : Relocation.isTranslocated(Bundle.main.bundleURL)
                                ? "Drag Clearance.app to Applications in Finder, then reopen it to connect the CLIs. "
                                   + "Until then, Codex and Antigravity refresh every 5 minutes."
                                : "Moves Clearance to Applications and connects the CLIs. "
                                   + "Until then, Codex and Antigravity refresh every 5 minutes.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.callout).padding(16)
                Divider()
            }
            HStack {
                Button { settings.toggle() } label: {
                    Label(settings ? "Done" : "Settings", systemImage: settings ? "checkmark" :
                            monitor.settingsError == nil ? "gearshape" : "exclamationmark.triangle")
                }
                if monitor.updatingSettings {
                    Text("Updating…").font(.caption).foregroundStyle(.secondary)
                } else if monitor.settingsError != nil && !settings {
                    Text("Check CLI settings").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(PanelButton())
            .padding(.horizontal, 16).padding(.vertical, 11)
        }
        .frame(width: 358)
        .onAppear { login = SMAppService.mainApp.status == .enabled }
    }

    /// Size to content unless it would push the menu controls off the current screen.
    private var usageList: some View {
        let height = NSScreen.main?.visibleFrame.height ?? 800
        let reserved: CGFloat = settings ? (monitor.settingsError == nil ? 310 : 375) : 165
        let limit = max(120, height - reserved)
        return ViewThatFits(in: .vertical) {
            sections
            ScrollView { sections }.frame(height: limit)
        }
        .frame(maxHeight: limit)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Provider.allCases, id: \.self) { provider in
                if provider != .codex { Divider() }
                ProviderSection(provider: provider, snapshot: monitor.readings[provider], now: monitor.now,
                                error: monitor.failures[provider], busy: monitor.busy.contains(provider))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func setLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginError = "Check Login Items in System Settings." }
        login = SMAppService.mainApp.status == .enabled
        if SMAppService.mainApp.status == .requiresApproval {
            loginError = "Allow Clearance in System Settings under Login Items."
        }
    }
}

private struct PanelButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.accentColor)
            .opacity(configuration.isPressed ? 0.55 : 1)
            // A larger target and a keyboard focus ring that sits evenly around the label,
            // without moving the label off the panel's margins.
            .padding(.horizontal, 6).padding(.vertical, 3)
            .contentShape(Rectangle())
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 6, style: .continuous))
            .padding(.horizontal, -6).padding(.vertical, -3)
    }
}
