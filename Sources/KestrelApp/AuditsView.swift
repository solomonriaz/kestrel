import SwiftUI

struct AuditsView: View {
    @Bindable var state: KestrelState

    var body: some View {
        let conflicts = state.snapshot?.conflicts ?? []
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Exposure & Conflict Audit")
                        .font(.system(size: 16, weight: .bold))
                    Text("Flags LAN-exposed dev servers, exposed databases, colliding PIDs, and long-lived orphan listeners.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StatusPill(
                    text: conflicts.isEmpty ? "CLEAN" : "\(conflicts.count) FINDINGS",
                    color: conflicts.isEmpty ? KestrelTheme.emerald : (state.criticalAlertCount > 0 ? KestrelTheme.coral : KestrelTheme.amber),
                    symbol: conflicts.isEmpty ? "checkmark.shield.fill" : "exclamationmark.triangle.fill"
                )
            }
            .padding(16)

            Divider().opacity(0.5)

            if conflicts.isEmpty {
                ContentUnavailableView(
                    "All Ports Clean",
                    systemImage: "checkmark.shield",
                    description: Text("No public database exposures, wildcard collisions, or stale dev ports detected.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(conflicts) { conflict in
                            let color = KestrelTheme.severityColor(conflict.severity)
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: conflict.severity == .critical ? "exclamationmark.octagon.fill" : (conflict.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill"))
                                    .font(.system(size: 20))
                                    .foregroundStyle(color)
                                    .padding(.top, 2)

                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 8) {
                                        StatusPill(text: conflict.kind.rawValue.uppercased(), color: color)
                                        Text(":\(conflict.port)")
                                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(conflict.title)
                                        .font(.system(size: 14, weight: .bold))
                                    Text(conflict.detail)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    Text("Recommendation: \(conflict.suggestion)")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(color)
                                }

                                Spacer()

                                if let firstID = conflict.affectedServiceIDs.first {
                                    Button("Inspect") {
                                        state.selectedServiceID = firstID
                                        state.selectedTab = .services
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                            .kestrelCard()
                        }
                    }
                    .padding(16)
                }
            }
        }
    }
}
