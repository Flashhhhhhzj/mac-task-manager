import Foundation
import AppKit
import ServiceManagement

enum AppRuntimePreferences {
    static let updateSpeedKey = "MonitorUpdateSpeed"
    static var updateSpeed: String { UserDefaults.standard.string(forKey: updateSpeedKey) ?? "常规" }

    static func interval(for speed: String) -> TimeInterval? {
        switch speed {
        case "高": return 1
        case "低": return 4
        case "已暂停": return nil
        default: return 2
        }
    }

    static let alwaysOnTopKey = "AlwaysOnTop"
    static let minimizeOnUseKey = "MinimizeOnUse"
    static let hideWhenMinimizedKey = "HideWhenMinimized"
    static let nativeWindowControlsKey = "UseNativeWindowControls"
    static var usesNativeWindowControls: Bool { UserDefaults.standard.bool(forKey: nativeWindowControlsKey) }
    static var alwaysOnTop: Bool { UserDefaults.standard.bool(forKey: alwaysOnTopKey) }
    static var hideWhenMinimized: Bool { UserDefaults.standard.bool(forKey: hideWhenMinimizedKey) }
    static let launchAtLoginKey = "LaunchAtLoginEnabled"
    static let hideMainWindowAtLoginKey = "HideMainWindowAtLoginEnabled"
    static let keepRunningAfterWindowCloseKey = "KeepRunningAfterWindowCloseEnabled"
    static let compactMenuBarListKey = "CompactMenuBarListEnabled"
    static let showProcessPIDKey = "ShowProcessPID"
    static var showsProcessPID: Bool { UserDefaults.standard.bool(forKey: showProcessPIDKey) }
    static let processHighlightKey = "ProcessSelectionHighlight"
    static let menuBarMetricsKey = "MenuBarVisibleMetrics"
    static let hideDockIconKey = "HideDockIconEnabled"

    static var hidesDockIcon: Bool {
        UserDefaults.standard.bool(forKey: hideDockIconKey)
    }

    static func setHidesDockIcon(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: hideDockIconKey)
        applyDockIconPreference()
    }

    static func applyDockIconPreference() {
        NSApp.setActivationPolicy(hidesDockIcon ? .accessory : .regular)
    }

    static var isLaunchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static var hidesMainWindowAtLogin: Bool {
        UserDefaults.standard.bool(forKey: hideMainWindowAtLoginKey)
    }

    static func setHidesMainWindowAtLogin(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: hideMainWindowAtLoginKey)
    }

    static func shouldHideMainWindowOnLaunch(event: NSAppleEventDescriptor?) -> Bool {
        hidesMainWindowAtLogin && event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    static var keepsRunningAfterWindowClose: Bool {
        bool(forKey: keepRunningAfterWindowCloseKey)
    }

    static var loginStatusDescription: String {
        switch SMAppService.mainApp.status {
        case .requiresApproval: return "请在系统设置的登录项中允许本应用"
        case .notFound: return "系统未找到应用，请安装到应用程序目录后重试"
        default: return "登录 Mac 后自动启动 Mac-TaskManager"
        }
    }

    static func setLaunchAtLoginEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
                return
            }
            if service.status != .enabled { try service.register() }
        } else if service.status != .notRegistered {
            try service.unregister()
        }
        UserDefaults.standard.set(enabled, forKey: launchAtLoginKey)
    }

    static func setKeepsRunningAfterWindowClose(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: keepRunningAfterWindowCloseKey)
    }

    static func applyLaunchAtLoginPreference() {
        // Register the default only once. Respect subsequent changes in System Settings.
        guard UserDefaults.standard.object(forKey: launchAtLoginKey) == nil,
              Bundle.main.bundleURL.pathExtension == "app" else { return }
        do {
            if SMAppService.mainApp.status == .notRegistered {
                try setLaunchAtLoginEnabled(true)
            } else {
                UserDefaults.standard.set(isLaunchAtLoginEnabled, forKey: launchAtLoginKey)
            }
        } catch {
            loginError = error.localizedDescription
        }
    }

    static var loginError: String?

    private static func bool(forKey key: String) -> Bool {
        guard UserDefaults.standard.object(forKey: key) != nil else { return true }
        return UserDefaults.standard.bool(forKey: key)
    }
}
