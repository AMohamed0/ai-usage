import AppKit
import SwiftUI
import ServiceManagement
import UsageCore
import Providers

@MainActor
struct UsageApp: App {
    private let monitor = Monitor()

    var body: some Scene {
        MenuBarExtra("AI Usage", systemImage: "gauge.medium") {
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
    private let cache = Cache()
    private let active: Bool
    private var timer: Timer?
    private var wake: NSObjectProtocol?
    private var nextPoll = Date.distantPast

    init(active: Bool = true) {
        self.active = active
        guard active else { return }
        for provider in Provider.allCases { readings[provider] = cache.load(provider) }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        wake = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
    }

    func tick() {
        guard active else { return }
        now = Date()
        readings[.claude] = cache.load(.claude)
        if now >= nextPoll { refresh() }
    }

    func refresh() {
        now = Date()
        nextPoll = now.addingTimeInterval(300)
        readings[.claude] = cache.load(.claude)
        for provider in [Provider.codex, .antigravity] where !busy.contains(provider) {
            busy.insert(provider)
            Task {
                defer { busy.remove(provider) }
                do {
                    let value = try await Task.detached(priority: .utility) {
                        try Commands().read(provider)
                    }.value
                    readings[provider] = value
                    now = Date()
                    failures[provider] = nil
                    do { try cache.save(value, for: provider) }
                    catch { failures[provider] = "Couldn’t save the latest reading." }
                } catch {
                    failures[provider] = Self.message(for: error, provider: provider)
                }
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
    @State private var settings = false
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("AI Usage").font(.title3.bold())
                Text("Remaining · Resets in").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !monitor.busy.isEmpty { ProgressView().controlSize(.small) }
                Button { monitor.refresh() } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 22, height: 22)
                }
                .buttonStyle(PanelButton())
                .disabled(!monitor.busy.isEmpty)
                .help("Refresh Codex and Antigravity and reload the Claude reading")
                .accessibilityLabel("Refresh usage")
                .keyboardShortcut("r")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            ViewThatFits(in: .vertical) {
                sections
                ScrollView { sections }
            }
            .frame(maxHeight: 480)
            Divider()
            if settings {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Open at login", isOn: Binding(get: { login }, set: setLogin))
                    if let loginError { Text(loginError).foregroundStyle(.secondary) }
                    Text("Codex and Antigravity refresh every 5 minutes. Claude updates during CLI use.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout).padding(16)
                Divider()
            }
            HStack {
                Button { settings.toggle() } label: {
                    Label(settings ? "Done" : "Settings", systemImage: settings ? "checkmark" : "gearshape")
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(PanelButton())
            .padding(.horizontal, 16).padding(.vertical, 11)
        }
        .frame(width: 358)
        .onAppear {
            monitor.tick()
            login = SMAppService.mainApp.status == .enabled
        }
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
            loginError = "Allow AI Usage in System Settings under Login Items."
        }
    }
}

private struct PanelButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.accentColor)
            .opacity(configuration.isPressed ? 0.55 : 1)
            .contentShape(Rectangle())
    }
}
