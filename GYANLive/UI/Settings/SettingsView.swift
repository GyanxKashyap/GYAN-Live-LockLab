import SwiftUI

struct SettingsView: View {
    @Bindable var configuration: ConfigurationManager
    let state: AppState
    let service: WallpaperService

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    var body: some View {
        Form {
            Section("Wallpaper") {
                LabeledContent("Default") {
                    Text(state.wallpaper?.displayName ?? (state.overrides.isEmpty ? "None" : "None (per-display choices below)"))
                        .foregroundStyle(state.wallpaper == nil ? .secondary : .primary)
                }
                if let problem = state.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                HStack {
                    Button(state.wallpaper == nil ? "Choose…" : "Change…") { service.chooseWallpaper() }
                    Button("Remove") { service.remove() }
                        .disabled(state.wallpaper == nil)
                }
            }

            if state.displays.count > 1 {
                Section("Displays") {
                    ForEach(state.displays) { display in
                        LabeledContent(display.name) {
                            HStack {
                                Text(state.overrides[display.uuid]?.displayName ?? "Default")
                                    .foregroundStyle(state.overrides[display.uuid] == nil ? .secondary : .primary)
                                Button("Choose…") { service.chooseWallpaper(for: .display(uuid: display.uuid)) }
                                Button("Use Default") { service.removeOverride(for: display.uuid) }
                                    .disabled(state.overrides[display.uuid] == nil)
                            }
                        }
                    }
                    Text("Displays without their own choice show the default wallpaper above.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            Section("Performance") {
                Picker("Mode", selection: $configuration.configuration.performanceMode) {
                    ForEach(PerformanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Text(configuration.configuration.performanceMode.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Toggle("Pause wallpaper on battery power", isOn: $configuration.configuration.pauseOnBattery)
            }

            Section("Display") {
                Picker("Scaling", selection: $configuration.configuration.scaling) {
                    ForEach(ScalingMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            Text("GYAN LockLab \(version) · Everything stays on your Mac. No network, no telemetry.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.bottom, 10)
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}
