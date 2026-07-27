import AudioCore
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AppSound")
                .font(.headline)

            if model.hasPermissionProblem {
                permissionBanner
            }

            // Default output
            VStack(alignment: .leading, spacing: 2) {
                Text("Default output").font(.caption).foregroundStyle(.secondary)
                Text(model.config.defaultOutput?.name ?? "System default")
                    .font(.subheadline).fontWeight(.medium)
            }

            Divider()

            // Rules
            if model.config.rules.isEmpty {
                Text("No app rules yet.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.config.rules) { rule in
                        HStack(spacing: 8) {
                            StatusDot(status: model.status(for: rule))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(rule.displayName).font(.subheadline)
                                Text("→ \(rule.target.name)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(model.status(for: rule).label)
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button("Configure…") {
                    openWindow(id: "config")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Audio recording permission needed", systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.orange)
            Button("Open Privacy Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    NSWorkspace.shared.open(url)
                }
            }
            .font(.caption)
        }
        .padding(8)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }
}

struct StatusDot: View {
    let status: RuleStatus
    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
    }
    private var color: Color {
        switch status {
        case .routing: return .green
        case .matchesDefault: return .blue
        case .appNotRunning: return .secondary
        case .deviceDisconnected: return .orange
        case .error: return .red
        }
    }
}

extension RuleStatus {
    var label: String {
        switch self {
        case .routing: return "Routing"
        case .matchesDefault: return "Default"
        case .appNotRunning: return "Idle"
        case .deviceDisconnected: return "Unplugged"
        case .error: return "Error"
        }
    }
}
