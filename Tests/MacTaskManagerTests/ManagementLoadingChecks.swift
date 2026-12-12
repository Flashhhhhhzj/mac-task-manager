import AppKit
import MacManagement

// These checks never open settings or install an authorized helper.
enum FanHelperRegistration { static func openSystemSettings() {} }

@main
enum ManagementLoadingChecks {
    static func main() throws {
        precondition(Bundle.main.bundleIdentifier == "local.MacTaskManager.LoadingChecks", "Run only inside the dedicated test bundle")
        let helper = SystemManagementAuthorization.bundledURL
        try FileManager.default.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
        let script = """
        #!/bin/sh
        case "$1" in
          catalog-user) printf '%s' '[{"identifier":{"domain":"gui/\(getuid())","label":"org.example.fixture"},"name":"Fixture","summary":"Fixture","plistPath":"/tmp/org.example.fixture.plist","startsAutomatically":true,"enabled":true,"loaded":true}]' ;;
          catalog-system) printf '[]' ;;
          catalog-startup) exec /bin/sleep 30 ;;
          *) exit 1 ;;
        esac
        """
        try Data(script.utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        let workspace = ManagementWorkspace()
        workspace.activate(.startup)
        wait(until: { workspace.startup.count == 1 }, timeout: 3)
        if workspace.startup.isEmpty { print(workspace.diagnostics); fflush(stdout) }
        precondition(workspace.startup.count == 1, "Readable rows must appear before login-item metadata finishes")
        workspace.activate(.services)
        wait(until: { !workspace.isLoading }, timeout: 3)
        precondition(!workspace.isLoading && workspace.services.count == 1, "A blocked startup read must not block Services")
        workspace.deactivate(.services)
        workspace.activate(.startup)
        precondition(workspace.isLoading, "Returning to an in-flight page must retain its own loading state")
        wait(until: { !workspace.isLoading }, timeout: 12)
        precondition(!workspace.isLoading && workspace.startup.count == 1)
        precondition(workspace.message?.contains("登录项目及应用信息") == true, "A timeout must report the failed stage")
        precondition(workspace.diagnostics["启动应用.loading"] == "false")
        workspace.deactivate(.startup)
        // Complete a startup read while another page is active. Its cache must
        // retain the service records used to generate its rows.
        let quick = script.replacingOccurrences(of: "exec /bin/sleep 30", with: """
            printf '%s' '{"items":[{"id":"fixture","name":"Fixture","publisher":"Test","source":"test","requiresSettings":false,"service":{"domain":"gui/\(getuid())","label":"org.example.fixture"}}],"warnings":[]}'
            """)
        try Data(quick.utf8).write(to: helper)
        let cached = ManagementWorkspace()
        cached.activate(.startup)
        cached.deactivate(.startup)
        wait(until: { cached.diagnostics["启动应用.loading"] == "false" }, timeout: 5)
        cached.activate(.startup)
        guard let id = cached.startup.first?.service else { preconditionFailure("Missing cached row") }
        precondition(cached.startupServices[id]?.manageable == true)
        cached.deactivate(.startup)
        print("ManagementLoadingChecks: partial rows, independent pages, timeout and diagnostic state passed")
    }
    private static func wait(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    }
}
