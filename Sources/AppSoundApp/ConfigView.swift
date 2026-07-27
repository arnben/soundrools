import AppKit
import AudioCore
import SwiftUI
import UniformTypeIdentifiers

struct ConfigView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                defaultSection

                rulesSection

                Toggle("Launch at login", isOn: Binding(
                    get: { model.config.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)
            }
            .padding(20)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("AppSound").font(.title2).bold()
            Text("Send each app's audio to the device you choose.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    // MARK: - Default output

    private var defaultSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Default output").font(.headline)
            Text("Apps without a rule play here.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Default output", selection: Binding(
                get: { model.config.defaultOutput?.uid ?? "" },
                set: { model.setDefault(uid: $0) }
            )) {
                Text("System default").tag("")
                ForEach(model.devices) { device in
                    Text(device.name).tag(device.uid)
                }
            }
            .labelsHidden()
        }
    }

    // MARK: - Rules

    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("App rules").font(.headline)
                Spacer()
                Button {
                    addApp()
                } label: {
                    Label("Add app…", systemImage: "plus")
                }
            }

            if model.config.rules.isEmpty {
                Text("No rules yet. Click “Add app…” to route an application.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(model.config.rules) { rule in
                    ruleRow(rule)
                    Divider()
                }
            }
        }
    }

    private func ruleRow(_ rule: AppRule) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                StatusDot(status: model.status(for: rule))
                VStack(alignment: .leading, spacing: 1) {
                    Text(rule.displayName).fontWeight(.medium)
                    Text(rule.bundleID).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: Binding(
                    get: { rule.target.uid },
                    set: { model.setRuleTarget(bundleID: rule.bundleID, deviceUID: $0) }
                )) {
                    // Keep the stored device visible even if currently disconnected.
                    if !model.devices.contains(where: { $0.uid == rule.target.uid }) {
                        Text("\(rule.target.name) (offline)").tag(rule.target.uid)
                    }
                    ForEach(model.devices) { device in
                        Text(device.name).tag(device.uid)
                    }
                }
                .labelsHidden()
                .frame(width: 190)

                Button(role: .destructive) {
                    model.removeRule(bundleID: rule.bundleID)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }

            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").font(.caption2).foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { Double(rule.volume) },
                    set: { model.setRuleVolume(bundleID: rule.bundleID, volume: Float($0)) }
                ), in: 0...1)
                Text("\(Int((rule.volume * 100).rounded()))%")
                    .font(.caption2).foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }
            .padding(.leading, 16)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Add app via file picker (canonical bundle ID)

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        panel.message = "Choose an application to route."

        guard panel.runModal() == .OK, let url = panel.url,
              let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return }

        let name = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")

        // Default the new rule's target to the first device that isn't the default.
        let target = model.devices.first { $0.uid != model.config.defaultOutput?.uid }
            ?? model.devices.first
        guard let target else { return }

        model.addRule(bundleID: bundleID, displayName: name, deviceUID: target.uid)
    }
}
