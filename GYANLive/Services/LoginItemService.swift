import ServiceManagement

/// Wraps SMAppService.mainApp. The system is the source of truth: the user can
/// toggle the item in System Settings → General → Login Items too, so the app
/// reads the real status at launch instead of trusting its saved preference.
enum LoginItemService {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// True when macOS wants the user to approve the item in System Settings.
    static var requiresApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
        Log.config.info("Launch at login \(enabled ? "enabled" : "disabled", privacy: .public)")
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
