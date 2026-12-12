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
                    status((busy ? "Updating · " : stale ? "Stale · " : "") + age(snapshot.at), at: snapshot.at)
                }
            }
            if let snapshot {
                ForEach(snapshot.rows.indices, id: \.self) { index in
                    let item = snapshot.rows[index]
                    if !item.group.isEmpty && (index == 0 || snapshot.rows[index - 1].group != item.group) {
                        HStack {
                            Text(item.group).font(.callout.weight(.medium)).foregroundColor(.secondary)
                            Spacer()
                            // Windows kept from an earlier reading show how old the oldest one is.
                            if let oldest = snapshot.rows.filter({ $0.group == item.group })
                                .map({ $0.updated(fallback: snapshot.at) }).min(), oldest < snapshot.at {
                                let stale = now.timeIntervalSince(oldest) > 600 || error != nil
                                status((stale ? "Stale · " : "") + age(oldest), at: oldest)
                            }
                        }
                    }
                    QuotaRow(item: item, now: now, stale: item.stale(at: now, fallback: snapshot.at) || error != nil)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(.callout)
            } else if provider == .claude && (snapshot == nil || snapshot?.stale(at: now) == true ||
                                                 snapshot?.rows.contains { $0.expired(at: now) } == true) {
                Text("Use Claude Code while signed in to update limits.").font(.callout).foregroundStyle(.secondary)
            } else if snapshot?.rows.isEmpty == true {
                Text("No active limits reported.").font(.callout).foregroundStyle(.secondary)
            } else if snapshot == nil && busy {
                Text("Checking allowance…").font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private func status(_ text: String, at date: Date) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .help("Last updated " + date.formatted(date: .abbreviated, time: .standard))
            .accessibilityLabel(text.replacingOccurrences(of: " · ", with: ", ") + ". Last updated "
                                + date.formatted(date: .omitted, time: .shortened))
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
                        let tint: Color = stale ? .secondary : (item.exhausted || item.low) ? .orange : .accentColor
                        Capsule().fill(Color.secondary.opacity(0.18))
                            .overlay(alignment: .leading) {
                                Capsule().fill(tint).frame(width: proxy.size.width * percent / 100)
                            }
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                } else { Spacer() }
                HStack(spacing: 3) {
                    if item.exhausted {
                        Text("Used up")
                            .fontWeight(.semibold)
                            .foregroundColor(stale ? .secondary : .primary)
                            .fixedSize(horizontal: true, vertical: false)
                    } else {
                        if item.low {
                            Text("Low").font(.caption2.bold()).foregroundColor(.primary)
                        }
                        Text(amount)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .frame(minWidth: 68, alignment: .trailing)
                .accessibilityLabel(item.exhausted ? "Used up" : "\(amount) remaining")
                if let reset = item.reset {
                    Text(countdown(reset.timeIntervalSince(now)))
                        .foregroundColor(.secondary)
                        .frame(width: 68, alignment: .trailing)
                        .help("Resets " + reset.formatted())
                        .accessibilityLabel("Resets " + reset.formatted())
                } else {
                    let full = item.percent == 100
                    Text(full ? "Full" : "No ETA")
                        .foregroundStyle(.secondary)
                        .frame(width: 68, alignment: .trailing)
                        .help(full ? "Full allowance. No reset time reported." : "The provider didn’t report a reset time.")
                        .accessibilityLabel(full ? "Full allowance, no reset time reported" : "No reset time reported")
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
