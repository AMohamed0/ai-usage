import SwiftUI
import UsageCore

struct ProviderSection: View {
    let provider: Provider
    let snapshot: Snapshot?
    let now: Date
    let error: String?
    let busy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(provider.name).font(.headline)
                Spacer()
                if let snapshot {
                    let stale = snapshot.stale(at: now) || error != nil
                    Text((stale ? "Stale · " : "") + age(snapshot.at))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help(snapshot.at.formatted(date: .abbreviated, time: .standard))
                }
            }
            if let snapshot {
                ForEach(snapshot.rows.indices, id: \.self) { index in
                    let item = snapshot.rows[index]
                    if !item.group.isEmpty && (index == 0 || snapshot.rows[index - 1].group != item.group) {
                        Text(item.group).font(.callout.weight(.medium)).foregroundColor(.secondary)
                    }
                    QuotaRow(item: item, now: now, stale: snapshot.stale(at: now) || error != nil)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(.callout)
            } else if provider == .claude && (snapshot == nil || snapshot?.stale(at: now) == true ||
                                                 snapshot?.rows.contains { $0.expired(at: now) } == true) {
                Text("Use Claude Code while signed in to update limits.").font(.callout).foregroundStyle(.secondary)
            } else if snapshot == nil && busy {
                Text("Checking allowance…").font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private func age(_ date: Date) -> String {
        let elapsed = now.timeIntervalSince(date)
        return elapsed < 60 ? "Just now" : countdown(elapsed) + " ago"
    }
}

private struct QuotaRow: View {
    let item: UsageCore.Window
    let now: Date
    let stale: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(item.label).foregroundColor(.primary).frame(width: 66, alignment: .leading)
            if item.expired(at: now) {
                Spacer()
                Text("Awaiting refresh").foregroundStyle(.secondary)
            } else {
                if let percent = item.percent {
                    GeometryReader { proxy in
                        let tint: Color = stale ? .secondary : item.low ? .orange : .accentColor
                        Capsule().fill(Color.secondary.opacity(0.18))
                            .overlay(alignment: .leading) {
                                Capsule().fill(tint).frame(width: proxy.size.width * percent / 100)
                            }
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                } else { Spacer() }
                HStack(spacing: 3) {
                    if item.low {
                        Text("Low").font(.caption2.bold()).foregroundColor(.primary)
                    }
                    Text(amount).fontWeight(.semibold).foregroundColor(.primary)
                }
                .frame(minWidth: 65, alignment: .trailing)
                .accessibilityLabel("\(amount) remaining")
                if let reset = item.reset {
                    Text(countdown(reset.timeIntervalSince(now)))
                        .foregroundColor(.secondary)
                        .frame(width: 68, alignment: .trailing)
                        .help("Resets " + reset.formatted())
                        .accessibilityLabel("Resets " + reset.formatted())
                } else {
                    Text("No reset").foregroundStyle(.secondary).frame(width: 68, alignment: .trailing)
                }
            }
        }
        .font(.callout.monospacedDigit())
        .accessibilityElement(children: .combine)
    }

    private var amount: String {
        if let percent = item.percent {
            if percent > 0 && percent < 1 { return "<1%" }
            return "\(Int(percent.rounded(.down)))%"
        }
        return (item.count ?? 0).formatted() + " left"
    }
}
