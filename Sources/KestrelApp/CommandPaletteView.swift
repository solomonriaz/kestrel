import SwiftUI

struct CommandPaletteView: View {
    @Bindable var state: KestrelState
    @State private var query = ""
    @FocusState private var isFocused: Bool

    private struct PaletteItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let symbol: String
        let color: Color
        let action: () -> Void
    }

    private var allItems: [PaletteItem] {
        var items: [PaletteItem] = [
            PaletteItem(id: "act-refresh", title: "Refresh Telemetry", subtitle: "Scan lsof, ps, and project repos now", symbol: "arrow.clockwise", color: KestrelTheme.emerald) {
                Task { await state.refreshNow() }
            },
            PaletteItem(id: "act-pause", title: state.isPaused ? "Resume Polling" : "Pause Polling", subtitle: "Toggle background sampling", symbol: state.isPaused ? "play.fill" : "pause.fill", color: KestrelTheme.amber) {
                state.togglePause()
            },
            PaletteItem(id: "act-sim", title: "Simulate Forensic Spike", subtitle: "Append a sample CPU spike event", symbol: "bolt.badge.clock", color: KestrelTheme.cyan) {
                state.simulateSpike()
            },
            PaletteItem(id: "act-export", title: "Export Markdown Report…", subtitle: "Save snapshot & events as Markdown", symbol: "square.and.arrow.up", color: KestrelTheme.slate) {
                state.exportMarkdownReport()
            },
        ]

        for tab in DashboardTab.allCases {
            items.append(
                PaletteItem(id: "tab-\(tab.rawValue)", title: "Go to \(tab.rawValue)", subtitle: "Switch observatory section", symbol: tab.symbolName, color: KestrelTheme.slate) {
                    state.selectedTab = tab
                }
            )
        }

        for svc in state.activeServices {
            items.append(
                PaletteItem(id: "svc-\(svc.id)", title: "Inspect :\(svc.socket.port) · \(svc.groupTitle)", subtitle: "\(svc.socket.processName) (PID \(svc.socket.pid))", symbol: svc.archetype.symbolName, color: KestrelTheme.archetypeColor(svc.archetype)) {
                    state.selectedServiceID = svc.id
                    state.selectedTab = .services
                }
            )
            if svc.archetype.prefersBrowser {
                items.append(
                    PaletteItem(id: "open-\(svc.id)", title: "Open \(svc.socket.browserURLString)", subtitle: svc.label, symbol: "arrow.up.right.square", color: KestrelTheme.emerald) {
                        state.openInBrowser(svc)
                    }
                )
            }
            if svc.safety.canTerminate {
                items.append(
                    PaletteItem(id: "kill-\(svc.id)", title: "Stop :\(svc.socket.port) (\(svc.socket.processName))", subtitle: "Send SIGTERM to PID \(svc.socket.pid)", symbol: "stop.circle", color: KestrelTheme.coral) {
                        state.requestTerminate(service: svc, force: false)
                    }
                )
            }
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return Array(items.prefix(14)) }
        return items.filter {
            $0.title.lowercased().contains(trimmed) || $0.subtitle.lowercased().contains(trimmed)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                TextField("Jump to port, repo, tab, or action…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isFocused)
                    .onSubmit {
                        if let first = allItems.first {
                            first.action()
                            state.isCommandPaletteOpen = false
                        }
                    }
                Button {
                    state.isCommandPaletteOpen = false
                } label: {
                    Text("ESC")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider().opacity(0.6)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(allItems) { item in
                        Button {
                            item.action()
                            state.isCommandPaletteOpen = false
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 13))
                                    .foregroundStyle(item.color)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(item.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "return")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if allItems.isEmpty {
                        Text("No matching commands")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(24)
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 320)
        }
        .frame(width: 540)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(KestrelTheme.subtleBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 32, y: 16)
        .onAppear {
            isFocused = true
        }
    }
}
