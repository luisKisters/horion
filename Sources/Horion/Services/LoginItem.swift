import ServiceManagement

/// "Open at login": macOS keeps the setting (System Settings, General, Login Items), so Horion reads it from there.
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        guard on != isOn else { return }
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch {
            Log.error(.settings, "login item not changed", .flag("on", on), .error(error))
        }
        // Turned off in System Settings before: only there it can be allowed again.
        if on && SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}
