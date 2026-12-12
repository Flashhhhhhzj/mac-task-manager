import AppKit
import Security

public struct StartupItem: Identifiable, Codable {
    public let id: String
    public var name: String
    public var publisher: String
    public var path: String?
    public var enabled: Bool?
    public var source: String
    public var service: ServiceIdentifier?
    public var requiresSettings = false
    public var protectionReason: String?
    public var backgroundIdentifier: String?
    public var state: String { requiresSettings && protectionReason != nil ? "等待系统允许" : enabled.map { $0 ? "已启用" : "已禁用" } ?? "未知" }
    public var impact: String { enabled.map { $0 ? "未计量" : "无" } ?? "—" }
}

public struct StartupCatalogRequest: Codable {
    public let services: [ServiceRecord]
    public let backgroundOutput: String?
    public init(services: [ServiceRecord], backgroundOutput: String?) {
        self.services = services; self.backgroundOutput = backgroundOutput
    }
}

public struct StartupCatalogResult: Codable {
    public let items: [StartupItem]
    public let warnings: [String]
    public init(items: [StartupItem], warnings: [String]) { self.items = items; self.warnings = warnings }
}

public enum StartupCatalog {
    // The read-only subprocess must use the application's existing login-item preferences.
    private static let preferences = UserDefaults(suiteName: "local.Mac-TaskManager") ?? .standard
    static let disabledLoginKey = "DisabledLegacyLoginItems"

    public static func load(services: [ServiceRecord], backgroundOutput: String? = nil) -> (items: [StartupItem], warnings: [String]) {
        var warnings: [String] = []
        var items = serviceItems(services, enrichMetadata: true)
        var background: [StartupItem] = []
        if let backgroundOutput {
            if backgroundOutput.contains("Records for UID ") { background = parseBTM(backgroundOutput, uid: getuid()) }
            else { warnings.append("无法识别 macOS 后台项目列表。") }
        }
        for index in items.indices {
            if let label = items[index].service?.label,
               let metadata = background.first(where: { $0.backgroundIdentifier == label }) {
                if items[index].enabled == nil { items[index].enabled = metadata.enabled }
                if items[index].publisher == "—" { items[index].publisher = metadata.publisher }
                if items[index].name == label { items[index].name = metadata.name }
            }
        }
        let knownPaths = Set(items.compactMap { $0.path.map { URL(fileURLWithPath: $0).standardizedFileURL.path } })
        let knownLabels = Set(items.compactMap(\.service?.label))
        items += background.filter { item in
            !knownLabels.contains(item.backgroundIdentifier ?? "")
                && !(item.path.map { knownPaths.contains(URL(fileURLWithPath: $0).standardizedFileURL.path) } ?? false)
        }
        // Keep recovery paths from older builds, but prefer macOS's live record.
        let livePaths = Set(items.compactMap(\.path))
        for path in preferences.stringArray(forKey: disabledLoginKey) ?? [] where !livePaths.contains(path) {
            let url = URL(fileURLWithPath: path)
            items.append(StartupItem(id: "login:\(path)", name: applicationName(path) ?? url.deletingPathExtension().lastPathComponent,
                publisher: publisher(path), path: path, enabled: nil,
                source: "旧版禁用记录（可在登录项中重新添加）", requiresSettings: true))
        }
        var seen = Set<String>()
        return (items.filter { seen.insert($0.id).inserted }, warnings)
    }

    public static func serviceItems(_ services: [ServiceRecord], enrichMetadata: Bool = false) -> [StartupItem] {
        services.filter {
            $0.startsAutomatically && $0.plistPath?.hasPrefix("/System/") == false && !$0.identifier.label.hasPrefix("com.apple.")
                && !$0.identifier.label.hasPrefix("local.Mac-TaskManager.")
        }.map { service in
            let path = service.programPath
            return StartupItem(id: service.id, name: enrichMetadata ? applicationName(path) ?? service.name : service.name,
                publisher: enrichMetadata ? publisher(path) : "—", path: path ?? service.plistPath, enabled: service.enabled,
                source: service.identifier.domain == "system" ? "系统 LaunchDaemon" : "登录 LaunchAgent",
                service: service.identifier, protectionReason: service.protectionReason)
        }
    }

    public static func parseBTM(_ text: String, uid: UInt32) -> [StartupItem] {
        var currentUID: Int64?
        var fields: [String: String] = [:]
        var records: [(uid: Int64, fields: [String: String])] = []
        func appendRecord() {
            if let currentUID, currentUID == Int64(uid) || currentUID == -2, fields["Identifier"] != nil {
                records.append((currentUID, fields))
            }
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Records for UID ") {
                appendRecord(); fields = [:]
                currentUID = Int64(trimmed.dropFirst("Records for UID ".count).prefix { $0 == "-" || $0.isNumber })
            } else if trimmed.hasPrefix("#"), trimmed.hasSuffix(":"), Int(trimmed.dropFirst().dropLast()) != nil {
                appendRecord(); fields = [:]
            } else if let colon = trimmed.firstIndex(of: ":") {
                fields[String(trimmed[..<colon])] = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        appendRecord()
        let parents = Set(records.compactMap { $0.fields["Parent Identifier"] }.filter { $0 != "(null)" })
        func absolutePath(_ value: String?) -> String? {
            value.flatMap { $0.hasPrefix("file:") ? URL(string: $0)?.path : ($0.hasPrefix("/") ? $0 : nil) }
        }
        var result: [StartupItem] = []
        for record in records {
            let fields = record.fields
            guard let type = fields["Type"], let identifier = fields["Identifier"], !identifier.isEmpty else { continue }
            let disposition = fields["Disposition"] ?? ""
            let flags = Set(disposition.components(separatedBy: CharacterSet(charactersIn: "[],()")).map { $0.trimmingCharacters(in: .whitespaces) })
            let mainApp = record.uid == Int64(uid) && type.hasPrefix("app (") && (flags.contains("enabled") || (flags.contains("notified") && !parents.contains(identifier)))
            guard mainApp || type.contains("login item") || type.contains("agent") || type.contains("daemon") || type.hasPrefix("background tasks") else { continue }
            var path = absolutePath(fields["URL"]) ?? absolutePath(fields["Executable Path"])
            let parent = records.first { $0.fields["Identifier"] == fields["Parent Identifier"] }
            if path == nil, let base = absolutePath(parent?.fields["URL"]),
               let relative = fields["URL"], relative.hasPrefix("Contents/"), !relative.split(separator: "/").contains("..") {
                path = URL(fileURLWithPath: base).appendingPathComponent(relative).path
            }
            if path == nil, type.hasPrefix("background tasks") { path = absolutePath(parent?.fields["URL"]) }
            let enabled: Bool? = flags.contains("disabled") ? false : (flags.contains("enabled") ? !flags.contains("disallowed") : nil)
            func developerName(_ value: String?) -> String? { value.flatMap { $0.isEmpty || $0 == "(null)" ? nil : $0 } }
            let developer = developerName(fields["Developer Name"]) ?? developerName(parent?.fields["Developer Name"])
            let parts = identifier.split(separator: ".", maxSplits: 1)
            let serviceLabel = parts.count == 2 && UInt32(parts[0]) != nil ? String(parts[1]) : identifier
            let ownHelper = serviceLabel.hasPrefix("local.Mac-TaskManager.FanHelper") || serviceLabel.hasPrefix("local.Mac-TaskManager.SystemHelper")
            result.append(StartupItem(id: "btm:\(record.uid):\(identifier)", name: fields["Name"] ?? identifier,
                publisher: developer ?? "—", path: path, enabled: enabled,
                source: mainApp ? "macOS 登录应用" : "macOS 后台项目（\(type.components(separatedBy: " (")[0])）",
                requiresSettings: !ownHelper, protectionReason: ownHelper ? "请在设置中管理本软件的控制助手。" : flags.contains("disallowed") ? "需要在 macOS 登录项设置中允许。" : nil,
                backgroundIdentifier: serviceLabel))
        }
        return Dictionary(result.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).map(\.value)
    }

    public static func enclosingApplication(_ path: String?) -> URL? {
        guard let path, path.hasPrefix("/") else { return nil }
        // URL parent traversal can keep growing relative '..' paths on older Foundation versions.
        var components: [Substring] = []
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." {
                if !components.isEmpty { components.removeLast() }
            } else { components.append(part) }
        }
        guard let index = components.lastIndex(where: { $0.hasSuffix(".app") && $0 != ".app" }) else { return nil }
        return URL(fileURLWithPath: "/" + components[...index].joined(separator: "/"))
    }

    public static func applicationName(_ path: String?) -> String? {
        guard let app = enclosingApplication(path), let bundle = Bundle(url: app) else { return nil }
        return bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? app.deletingPathExtension().lastPathComponent
    }

    private static var publisherCache: [String: String] = [:]
    private static let publisherLock = NSLock()
    public static func publisher(_ path: String?) -> String {
        guard let path else { return "—" }
        let url = enclosingApplication(path) ?? URL(fileURLWithPath: path)
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "\(url.path):\(modified)"
        publisherLock.lock()
        let cached = publisherCache[key]
        publisherLock.unlock()
        if let cached { return cached }
        var code: SecStaticCode?
        var info: CFDictionary?
        var result = "—"
        if SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
           SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
           let certificates = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate], let certificate = certificates.first {
            result = (SecCertificateCopySubjectSummary(certificate) as String?) ?? "—"
        }
        publisherLock.lock(); publisherCache[key] = result; publisherLock.unlock()
        return result
    }
}
