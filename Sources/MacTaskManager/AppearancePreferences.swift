import SwiftUI

enum ProcessHighlight: String, CaseIterable {
    case none = "无"
    case blue = "蓝色"
    case green = "绿色"
    case purple = "紫色"
    case orange = "橙色"
    case red = "红色"

    static var current: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: AppRuntimePreferences.processHighlightKey) ?? "") ?? .none
    }

    var color: Color? {
        switch self {
        case .none: return nil
        case .blue: return TaskManagerStyle.accent
        case .green: return .green
        case .purple: return .purple
        case .orange: return .orange
        case .red: return .red
        }
    }
}

enum MenuBarMetric: String, CaseIterable, Identifiable {
    case cpu, gpu, memory, disk, network

    var id: String { rawValue }
    static let defaultRawValue = "memory,cpu"
    // Keep the original memory/CPU order when using the default selection.
    static let displayOrder: [Self] = [.memory, .cpu, .gpu, .disk, .network]

    static func selected(from rawValue: String) -> [Self] {
        let values = Set(rawValue.split(separator: ",").compactMap { Self(rawValue: String($0)) })
        if values.isEmpty && !rawValue.isEmpty { return [.memory, .cpu] }
        return displayOrder.filter { values.contains($0) }
    }

    static func toggling(_ metric: Self, in rawValue: String, enabled: Bool) -> String {
        var values = Set(selected(from: rawValue))
        if enabled { values.insert(metric) } else { values.remove(metric) }
        return displayOrder.filter { values.contains($0) }.map(\.rawValue).joined(separator: ",")
    }

    static var current: [Self] {
        selected(from: UserDefaults.standard.string(forKey: AppRuntimePreferences.menuBarMetricsKey) ?? defaultRawValue)
    }

    static func popoverWidth(for metrics: [Self]) -> CGFloat {
        196 + 42 + metrics.reduce(0) { $0 + $1.width }
    }

    static func visibleSort(_ sort: ProcessSort, metrics: [Self]) -> ProcessSort {
        guard !metrics.contains(where: { $0.column == sort.column }) else { return sort }
        var fallback = ProcessSort()
        if !metrics.contains(.memory) { fallback.select(metrics.first?.column ?? .name) }
        return fallback
    }

    var column: ProcessSortColumn {
        switch self {
        case .cpu: return .cpu
        case .gpu: return .gpu
        case .memory: return .memory
        case .disk: return .disk
        case .network: return .network
        }
    }

    var title: String { column.rawValue }

    var width: CGFloat {
        switch self {
        case .memory: return 100
        case .cpu, .gpu: return 88
        case .disk, .network: return 110
        }
    }

    func text(for resources: ProcessResourceValues) -> String {
        switch self {
        case .cpu: return percentage(resources.cpuUsage)
        case .gpu: return percentage(resources.gpuUsage)
        case .memory:
            let mb = Double(resources.memoryUsage) / 1_048_576
            return mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : String(format: "%.1f MB", mb)
        case .disk:
            let mb = resources.diskBytesPerSecond / 1_048_576
            return mb < 0.05 ? "0 MB/秒" : String(format: "%.1f MB/秒", mb)
        case .network:
            let mbps = resources.networkBytesPerSecond * 8 / 1_000_000
            return mbps < 0.05 ? "0 Mbps" : String(format: "%.1f Mbps", mbps)
        }
    }

    func intensity(for resources: ProcessResourceValues) -> Double {
        switch self {
        case .cpu: return resources.cpuUsage / 12
        case .gpu: return resources.gpuUsage / 40
        case .memory: return Double(resources.memoryUsage) / 1_048_576 / 900
        case .disk: return resources.diskBytesPerSecond / 1_048_576
        case .network: return resources.networkBytesPerSecond / 125_000
        }
    }

    private func percentage(_ value: Double) -> String {
        value < 0.05 ? "0%" : String(format: "%.1f%%", value)
    }
}
